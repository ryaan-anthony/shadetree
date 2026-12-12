# #584: "Ask to reschedule": one email asking the client to pick a new time for a booked visit,
# when the business turns out to be closed then (a closure, or hours changed after booking). The
# owner chooses visit by visit from the Hours page; nothing is sent automatically. The visit stays
# booked until someone moves or cancels it, and its history records the ask.
#
# Under the visit's lock: only a booked visit from today on, in a time the place is closed; one ask
# a minute (a double press sends one email); within the business's hourly client email budget. The
# email names the time asked about, and isn't sent if the visit has moved or ended by then.
class Admin::VisitRescheduleRequestsController < Admin::BaseController
  # OPS-03: what support may do while viewing as a member
  impersonation :allowed
  requires_permission :schedule
  before_action :require_confirmed_sender
  before_action :set_visit

  REPEAT_WITHIN = 1.minute

  def create
    email = @job.client.primary_email&.value
    return refuse("#{@job.client.display_name} has no email address. Call them instead.") unless email

    problem = nil
    sent = @visit.with_lock do
      next "That visit isn't booked any more." unless @visit.status == "scheduled" && @visit.scheduled_on >= place.today

      problem = OpeningHours.new(place).problems(@visit.scheduled_on, *(@visit.anytime? ? [] : [ @visit.starts_at, @visit.needs_open_until ])).first
      next "You're open then, so there's nothing to reschedule." unless problem
      next "#{@job.client.display_name} was just asked." if @visit.events.where(kind: "reschedule_asked", occurred_at: REPEAT_WITHIN.ago..).exists?
      next "That's a lot of emails to clients in an hour. Try again later." unless ClientEmailBudget.take(current_business)

      VisitEvent.record!(@visit, :reschedule_asked, by: current_user)
      VisitMailer.send_later(:reschedule, business: current_business, to: email, kind: "visit_reschedule", related: @job,
                             job_id: @job.id, visit_id: @visit.id, when: @visit.when_label,
                             closure: (problem.message.sub(/\AYou're closed/, "we're closed").chomp(".") if problem.kind == :closure))
      true
    end
    return refuse(sent) unless sent == true

    redirect_back_or_to admin_job_path(@job), notice: "Email on its way: #{@job.client.display_name} is asked to pick a new time for #{@visit.when_label}."
  end

  private

  def refuse(message) = redirect_back_or_to(admin_job_path(@job), alert: message)

  # The job's location (CAT-07), or the business for the main one.
  def place = @job.location.nil? || @job.location.primary? ? current_business : @job.location

  def set_visit
    @job = Job.includes(:location, client: :contact_methods).find_by_param!(params[:job_id])
    @visit = @job.visits.find_by_param!(params[:visit_id])
  end
end
