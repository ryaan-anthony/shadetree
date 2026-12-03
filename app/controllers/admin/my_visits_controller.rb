# JOB-04: one of the signed-in member's visits, from their day view: where and when, how to get
# in and reach the client, what to do, and Start / Complete. Any other visit is "not found".
class Admin::MyVisitsController < Admin::BaseController
  # OPS-03: what support may do while viewing as a member
  impersonation :allowed
  requires_permission :field_work
  before_action :set_visit

  def show
    @note = VisitNote.new # not through @visit.notes, which would list it
  end

  # JOB-11: starting a visit offers to start my timer (ticked).
  def start
    transition("Started. Complete it when you're done.") do
      @visit.start!(by: current_user)
      start_timer if params[:timer] == "1"
    end
  end

  def complete = transition("Completed. Nice work.") { @visit.complete!(by: current_user) }
  def reopen = transition("Reopened.") { @visit.reopen!(by: current_user) }

  # JOB-09: anyone going logs what they did from this visit, on each line (their own entries only).
  def work
    totals = @job.line_items.each_with_object({}) { |line, done| (value = params.dig(:done, line.id.to_s).to_s.strip).match?(NUMBER) && done[line.id] = value }
    changed = @job.log_work!(user: current_user, by: current_user, visit: @visit, totals:)
    redirect_to admin_my_visit_path(@visit, anchor: "visit-work"), notice: (changed.any? ? "Saved what you did." : "Nothing changed.")
  rescue Job::NotOpen, QuoteWork::Refused => error
    redirect_to admin_my_visit_path(@visit, anchor: "visit-work"), alert: error.message
  end

  def work_line
    item = CatalogItem.active.find_by(uid: params[:catalog_item].to_s) if params[:catalog_item].present?
    line = @job.add_site_line!(user: current_user, by: current_user, visit: @visit, catalog_item: item, name: params[:name], quantity: params[:quantity])
    redirect_to admin_my_visit_path(@visit, anchor: "visit-work"), notice: "Added #{line.name}."
  rescue Job::NotOpen, QuoteWork::Refused, ActiveRecord::RecordInvalid => error
    redirect_to admin_my_visit_path(@visit, anchor: "visit-work"), alert: error.message.delete_prefix("Validation failed: ")
  end

  # QTE-10: "Quote the rest": a member who quotes their assigned requests (QTE-07) drafts a new
  # quote for what this visit's job did short; it's their own draft, reviewed as QTE-07 says.
  def quote_the_rest
    return deny!(:quote_requests, "can't draft quotes") unless can?(:quote_requests)
    return redirect_to(admin_my_visit_path(@visit), alert: "This visit's job isn't from a quote.") unless @job.quote

    copy = @job.quote.quote_the_rest!(by: current_user)
    redirect_to edit_admin_quote_path(copy), notice: "Draft #{copy.number}: the rest of the work. Check it, then #{can?(:send_own_quotes) ? "send it" : "mark it ready for review"}."
  rescue Quote::WorkRefused => error
    redirect_to admin_my_visit_path(@visit), alert: error.message
  end

  NUMBER = /\A\d*\.?\d+\z/

  private

  def set_visit
    @visit = Visit.joins(:assignments).where(visit_assignments: { user_id: current_user.id })
                  .includes(:business, :assignees, :notes, job: [ :client, :property, { line_items: :catalog_item } ]).find_by_param!(params[:id])
    @job = @visit.job
  end

  def start_timer
    TimeTracking.start!(@visit.reload, user: current_user, line: TimeTracking.hourly_lines(@job).find { _1.id.to_s == params[:line].to_s }, at: params[:at], sent: params[:sent])
  rescue TimeTracking::Refused => error
    flash[:alert] = "Started, but your timer didn't: #{error.message}"
  end

  def transition(notice)
    yield
    redirect_to admin_my_visit_path(@visit), notice:
  rescue Visit::NotOpen => error
    redirect_to admin_my_visit_path(@visit), alert: error.message
  end
end
