# #580: keeping clients safe from businesses posing as someone else. One page, three lists:
# - Held sends: a business renamed after it had sent documents (#673: or with scam wording in its
#   first 14 days, or reported about twice; Business#request_send_review!) has its client email held
#   (ClientMailer.send_later) until an operator releases it (it goes out as it would have) or
#   suspends the business (it never goes; client links stop working, OPS-04).
# - Reports: what clients sent through "Report this email/page" (AbuseReport).
# - Template links: the business's email templates that link somewhere other than Shadetree.
# Releasing and suspending need a fresh code and are audited.
class Ops::SendReviewsController < Ops::BaseController
  before_action :require_recent_verification, only: :update

  def index
    Tenancy.across_businesses(reason: "operator trust review (#580)") do
      @held = Business.where.not(send_review_requested_at: nil).order(:send_review_requested_at).limit(100).to_a
      @held_emails = EmailMessage.held_for_review.where(business_id: @held.map(&:id)).includes(:related).order(:created_at).group_by(&:business_id)
      @reports = AbuseReport.unhandled.recent.includes(:business).limit(100).to_a
      @template_links = MessageTemplate.with_offsite_links.includes(:business).order(:business_id, :id).limit(500).select(&:links_flagged?)
    end
  end

  # decision: release (the held email goes now) or suspend (with a reason; nothing goes).
  def update
    business = Business.find_by!(uid: params[:id].to_s)
    return redirect_to(ops_send_reviews_path, alert: "#{business.name} has nothing waiting for a check.") unless business.send_review_pending?

    if params[:decision] == "suspend"
      reason = params[:reason].to_s.strip.first(500)
      return redirect_to(ops_send_reviews_path, alert: "Give a reason for suspending.") if reason.blank?
      return redirect_to(ops_send_reviews_path, alert: "Only an active business can be suspended.") unless business.active?

      Business.transaction do
        business.suspend!(reason:)
        Tenancy.with_business(business) { held_for(business).each { _1.cancel_hold!("Not sent: Shadetree suspended the business after a check.") } }
        business.clear_send_review!
        audit!("business.suspended", business:, reason:)
      end
      redirect_to ops_send_reviews_path, notice: "#{business.name} is suspended. Its held emails won't be sent, and its client links show as unavailable."
    else
      previous_name = business.send_review_previous_name
      reason, detail = business.send_review_reason || "rename", business.send_review_detail
      count = Business.transaction do
        # #673: a new account's emails beyond today's limit wait for tomorrow (ReleaseHeldEmailsJob).
        emails = Tenancy.with_business(business) { EmailMessage.release_held!(business, EmailMessage.held_for_review) }
        business.clear_send_review!
        audit!("business.sends_released", business:, count: emails.size, previous_name:, held_for: reason, detail:)
        emails.size
      end
      waiting = Tenancy.with_business(business) { EmailMessage.held_for_limit.count }
      redirect_to ops_send_reviews_path, notice: "Released #{helpers.pluralize(count, "email")} from #{business.name}. Its sends go straight out again." +
                                                 (waiting.positive? ? " #{helpers.pluralize(waiting, "email")} over a new account's daily limit go tomorrow." : "")
    end
  end

  def handle_report
    report = AbuseReport.find_by!(uid: params[:report].to_s)
    report.update!(handled_at: Time.current, handled_by: current_user)
    audit!("abuse_report.handled", business: report.business, report: report.uid)
    redirect_to ops_send_reviews_path(anchor: "reports"), notice: "Report marked handled."
  end

  # Template links an operator has looked at (a business's own website, a review page): hidden
  # until they change.
  def review_template
    template = Tenancy.across_businesses(reason: "operator template link review (#580)") { MessageTemplate.find_by!(uid: params[:template].to_s) }
    Tenancy.with_business(template.business) { template.update_columns(links_reviewed_digest: template.links_digest) }
    audit!("message_template.links_reviewed", business: template.business, template: template.uid, links: template.offsite_links)
    redirect_to ops_send_reviews_path(anchor: "template-links"), notice: "Links marked reviewed."
  end

  private

  def held_for(business) = Tenancy.with_business(business) { EmailMessage.held.order(:created_at).to_a }
end
