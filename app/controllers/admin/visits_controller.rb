# JOB-02: scheduling a job's visits (Owners and Admins, the `schedule` permission): book one,
# move it, change who's going, cancel or restore it, or mark it done. Every change is recorded
# with who made it.
class Admin::VisitsController < Admin::BaseController
  # OPS-03: what support may do while viewing as a member
  impersonation :allowed
  requires_permission :schedule
  include ClientAllowance
  before_action :set_job
  before_action :set_visit, only: %i[edit update cancel restore complete]
  before_action :require_open_job, only: %i[new create]
  # #579: while the team is over the plan's size, new visits wait (staff booking them here, or
  # putting a cancelled one back); existing ones still change, and a recurring quote's series keeps
  # booking what the client agreed to.
  before_action(only: %i[new create restore]) { redirect_to admin_job_path(@job), alert: TeamLimit.frozen_message(current_business) if TeamLimit.frozen?(current_business) }
  # #622: a location a smaller plan made inactive takes no new visits (booked ones carry on; a
  # recurring quote's series keeps booking what the client agreed to). Moving the job to the active
  # location, or upgrading, lets it book again.
  before_action(only: %i[new create restore]) { redirect_to admin_job_path(@job), alert: @job.location.not_taking_work_message("a new visit") if @job.location&.inactive? }
  # #615: booking a visit serves the job's client; at the plan's limit, a client not yet served this
  # period waits (a recurring quote's series still books what the client agreed to).
  before_action :require_client_allowance, only: %i[new create] # a restored visit is on a booked job: follow-on (owner, SF3)

  def new
    on = Visit.parse_date(params[:on]) # from the calendar's "Needs scheduling" (JOB-03); never a past day
    # Today on the job's own clock (CAT-07), as the calendar's slots are.
    @visit = @job.visits.new(scheduled_on: [ on, @job.location.today ].compact.max, timing: "window", start_time: "08:00", window_end_time: "10:00",
                             duration_minutes: @job.suggested_visit_minutes)
    prefill_from_schedule
  end

  # One visit, or one per day for work over several days. Warnings (hours, closures, someone
  # already booked) come back to the form first; "Schedule anyway" books it regardless.
  def create
    attrs = visit_params.merge(created_by: current_user)
    @visit = @job.visits.new(attrs)
    @hours = OpeningHours.new(@job.location) # CAT-07
    dates = Visit.plan_dates(attrs[:scheduled_on], through: params[:through], extra: params[:extra_dates],
                             skip_closed: params[:skip_closed] == "1", hours: @hours)
    if dates.size > Visit::MAX_DAYS
      @visit.errors.add(:base, "That's more than #{Visit::MAX_DAYS} days. Book them in parts.")
      return render :new, status: :unprocessable_content
    end
    visits = dates.empty? ? [ @visit ] : dates.each_with_index.map { |date, index| index.zero? ? @visit.tap { _1.scheduled_on = date } : @job.visits.new(attrs.merge(scheduled_on: date)) }
    unless visits.map(&:valid?).all?
      (visits - [ @visit ]).select { _1.errors.any? }.each { |other| other.errors.each { @visit.errors.add(:base, "#{other.scheduled_on.strftime("%a, %b %-d")}: #{_1.full_message}") } }
      return render :new, status: :unprocessable_content
    end
    return render(:new, status: :unprocessable_content) if warn?(visits) # Turbo only shows a form's non-redirect response with an error status

    Visit.transaction do
      claim_client_allowance!(@job)
      Visit.schedule_all!(visits, by: current_user, notify_client: notify_client?)
    end
    notice = visits.one? ? "Visit scheduled for #{@visit.when_label}." : "#{visits.size} visits scheduled, #{visits.first.scheduled_on.strftime("%b %-d")} to #{visits.last.scheduled_on.strftime("%b %-d")}."
    return redirect_after_setup_step(after_visit_path, notice:) if from_setup? # #618: from the checklist, back Home

    redirect_to(from_schedule? ? back_to_schedule(date: @visit.scheduled_on, focus: @visit.uid) : after_visit_path, notice:)
  rescue Visit::BadDates => error
    @visit.errors.add(:base, error.message)
    render :new, status: :unprocessable_content
  rescue ActiveRecord::RecordInvalid => error
    @visit.errors.add(:base, error.message.delete_prefix("Validation failed: ")) unless error.record == @visit
    render :new, status: :unprocessable_content
  rescue ClientAllowance::LimitReached
    refuse_new_client(admin_job_path(@job))
  rescue Visit::NotOpen => error # the job was finished meanwhile
    redirect_to after_visit_path, alert: error.message
  end

  def edit; end

  def update
    @visit.assign_attributes(visit_params)
    return render(:edit, status: :unprocessable_content) unless @visit.valid?
    return render(:edit, status: :unprocessable_content) if @visit.when_or_crew_changed? && warn?([ @visit ])

    @visit.reload.reschedule!(visit_params, by: current_user, notify_client: notify_client?)
    redirect_to after_visit_path, notice: [ "Visit saved: #{@visit.when_label}.", @visit.crew_told_sentence ].compact.join(" ")
  rescue ActiveRecord::RecordInvalid
    render :edit, status: :unprocessable_content
  rescue ActiveRecord::StaleObjectError
    redirect_to edit_admin_job_visit_path(@job, @visit), alert: "This visit was changed in another tab or by someone else. Here's the latest version."
  rescue Visit::NotOpen => error
    redirect_to after_visit_path, alert: error.message
  end

  def cancel = transition { @visit.cancel!(by: current_user, reason: params[:reason], notify_client: notify_client?) && "Visit on #{@visit.when_label} cancelled." }
  def restore = transition { @visit.restore!(by: current_user, notify_client: notify_client?) && "Visit on #{@visit.when_label} restored." }
  def complete = transition { @visit.complete!(by: current_user) && "Visit on #{@visit.when_label} marked done." }

  # #518: the visits ticked on the job page, marked done in one go (each as Mark completed does),
  # all or none. One finished meanwhile is skipped and said so.
  def complete_ticked
    ticked = @job.visits.where(uid: Array(params[:visit_ids]).grep(String).compact_blank).in_order.to_a
    return redirect_to(after_visit_path(anchor: "visits"), alert: "Check the visits to mark done.") if ticked.empty?

    done = Visit.transaction { ticked.select(&:open?).count { mark_done(_1) } }
    left = ticked.size - done
    return redirect_to(after_visit_path(anchor: "visits"), alert: "Nothing to mark: #{left == 1 ? "that visit is" : "those visits are"} already done or cancelled.") if done.zero?

    skipped = " #{left} #{left == 1 ? "was" : "were"} already done or cancelled." if left.positive?
    redirect_to after_visit_path(anchor: "visits"), notice: "#{done == 1 ? "1 visit" : "#{done} visits"} marked done.#{skipped}"
  rescue ActiveRecord::RecordInvalid => error
    redirect_to after_visit_path(anchor: "visits"), alert: "Nothing was marked done: #{error.message.delete_prefix("Validation failed: ")}"
  end

  private

  def require_client_allowance = (refuse_new_client(admin_job_path(@job)) unless client_allowed?(@job))

  # Back to the job, or to the schedule for someone who schedules but can't open jobs (ACC-07).
  def after_visit_path(anchor: nil) = can?(:office) ? admin_job_path(@job, anchor:) : admin_schedule_path(date: @visit&.scheduled_on)

  # QA #274: a slot on the calendar (Admin::ScheduleController#new_visit) gives the time it was
  # at (?at=HH:MM, a start time) and whose column it was in (?crew=); afterwards the form goes
  # back to the calendar (?from=schedule) as it was (view, person filter), with focus on the new
  # visit, or on Cancel the slot (falling back to the slot if the visit isn't shown there).
  def prefill_from_schedule
    if (at = params[:at].to_s[/\A(?:[01]\d|2[0-3]):[0-5]\d\z/])
      @visit.assign_attributes(timing: "exact", start_time: at, window_end_time: nil)
    end
    crew = current_business.business_users.active.find_by(user_id: params[:crew].to_i) if params[:crew].to_s.match?(/\A\d+\z/)
    @visit.assignee_ids = [ crew.user_id ] if crew&.can?(:field_work)
    # #289: a one-person crew is going; nobody has to remember to tick themselves.
    @sole_crew = current_business.sole_member_who_can(:field_work)
    @visit.assignee_ids = [ @sole_crew.user_id ] if @visit.assignee_ids.empty? && @sole_crew
  end

  # #518: invitations still waiting for people who'd work visits (they're offered once they accept).
  helper_method def invited_crew_count
    Invitation.pending.includes(:custom_role).count do |invitation|
      invitation.custom_role ? invitation.custom_role.grants?(:field_work) : Permissions.granted?(invitation.role, :field_work)
    end
  end

  helper_method def from_schedule? = params[:from] == "schedule"
  helper_method def calendar_params = Admin::ScheduleController.calendar_params(params)

  helper_method def back_to_schedule(date:, focus: nil)
    calendar = calendar_params
    date = Date.iso8601(calendar[:slot][5, 10]) if focus.nil? && calendar[:slot] # Cancel: the slot's day, on the calendar's clock
    admin_schedule_path({ date: date&.iso8601, view: calendar[:view], member: calendar[:member], focus: [ focus, calendar[:slot] ].compact.join(",") }.compact_blank)
  end

  def set_job = @job = Job.includes(:client, :property).find_by_param!(params[:job_id])

  # Shows the warnings unless these exact warnings were seen and confirmed ("Schedule anyway"):
  # the form carries a digest of what it showed, so a change after that is checked again.
  def warn?(visits)
    @warnings = VisitWarnings.for(visits, hours: @hours, name_requests: can?(:office)) # JOB-07: request follow-ups are office work
    @warnings.any? && params[:confirm] != self.class.digest(@warnings)
  end

  def self.digest(warnings) = Digest::SHA256.hexdigest(warnings.join("\n"))
  helper_method def confirm_digest = self.class.digest(@warnings)

  def require_open_job
    redirect_to after_visit_path, alert: "#{@job.number} is #{@job.status_label.downcase}. Reopen it to schedule visits." unless @job.open?
  end
  def set_visit
    @visit = @job.visits.includes(:assignees).find_by_param!(params[:id])
    @visit_label = @visit.when_label # before any change, for the page title
  end

  def mark_done(visit)
    visit.complete!(by: current_user)
    true
  rescue Visit::NotOpen # finished meanwhile
    false
  end

  def transition
    redirect_to after_visit_path(anchor: "visits"), notice: yield
  rescue Visit::NotOpen, ActiveRecord::RecordInvalid => error
    redirect_to after_visit_path(anchor: "visits"), alert: error.message.delete_prefix("Validation failed: ")
  end

  # JOB-05: "Email the client about this" unticked means they aren't told about this change.
  def notify_client? = params[:notify_client] != "0"

  def visit_params
    params.require(:visit).permit(:scheduled_on, :timing, :start_time, :window_end_time, :duration_hours, :instructions, :client_note, :lock_version, assignee_ids: [])
  end
end
