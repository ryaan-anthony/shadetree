# #584: "Ask to reschedule": one email asking the client to pick a new time for a booked visit,
# when the business turns out to be closed then (a closure, or hours changed after booking). The
# owner chooses visit by visit from the Hours page; nothing is sent automatically. The visit stays
# booked until someone moves or cancels it, and its history records the ask.
class Admin::VisitRescheduleRequestsController < Admin::BaseController
  # OPS-03: what support may do while viewing as a member
  impersonation :allowed
  requires_permission :schedule
  before_action :require_confirmed_sender
  before_action :set_visit

  def create
    email = @job.client.primary_email&.value
    return redirect_back_or_to(admin_job_path(@job), alert: "#{@job.client.display_name} has no email address. Call them instead.") unless email
    return redirect_back_or_to(admin_job_path(@job), alert: "That visit isn't booked any more.") unless @visit.status == "scheduled"

    reason = OpeningHours.new(@visit.job.location.then { _1.nil? || _1.primary? ? current_business : _1 })
                         .problems(@visit.scheduled_on, *(@visit.anytime? ? [] : [ @visit.starts_at, @visit.ends_at ])).first
    VisitMailer.send_later(:reschedule, business: current_business, to: email, kind: "visit_reschedule", related: @job,
                           job_id: @job.id, visit_id: @visit.id, closure: reason&.kind == :closure ? reason.message.sub(/\AYou're closed/, "we're closed").chomp(".") : nil)
    VisitEvent.record!(@visit, :reschedule_asked, by: current_user)
    redirect_back_or_to admin_job_path(@job), notice: "Email on its way: #{@job.client.display_name} is asked to pick a new time for #{@visit.when_label}."
  end

  private

  def set_visit
    @job = Job.includes(:client).find_by_param!(params[:job_id])
    @visit = @job.visits.find_by_param!(params[:visit_id])
  end
end
