# #580: the public form behind "Report this email" and "Report this page" on everything a client
# gets through Shadetree. No account; the link's signed token says which business, document and
# email it's about, so the client only says what looks wrong. Kept out by PLT-13's guards (hidden
# field, form token) and a rate limit per network. Each report is an ops item (AbuseReport).
class ReportsController < ApplicationController
  public_page!
  layout "marketing"
  ATTEMPTS = { limit: 5, within: 1.hour }.freeze
  rate_limit to: 20, within: 1.hour, by: -> { request.remote_ip }, only: :create, with: -> { too_many_requests(retry_after: 1.hour) }

  before_action :set_report, except: :sent

  def new; end

  def create
    return redirect_to(report_sent_path) if honeypot_filled? # bots see the usual page

    @report.assign_attributes(params.expect(abuse_report: %i[note reporter_email]))
    @report.assign_attributes(ip_address: request.remote_ip, user_agent: request.user_agent.to_s.first(255))
    problem = AbuseProtection::PROBLEMS[form_guard_problem("report")]
    problem ||= "We've had a lot of reports from your network. Try again later." if too_many_attempts?("report", **ATTEMPTS)
    @report.errors.add(:base, problem) if problem
    return render(:new, status: :unprocessable_content) if problem || !@report.valid?

    @report.save!
    redirect_to report_sent_path
  end

  def sent; end

  private

  def set_report
    @report = AbuseReport.from_token(params[:token])
    render "reports/not_found", status: :not_found unless @report
  end
end
