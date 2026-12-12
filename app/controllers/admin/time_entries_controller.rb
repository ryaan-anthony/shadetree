# JOB-11: time typed, changed or taken out. A member adds and edits their own time on visits they
# go on (from My day); office access adds and edits anyone's (from the job page). Every change is
# kept with who, when and the previous values (TimeTracking). Another business's entries, and a
# member's view of anyone else's, are not found.
class Admin::TimeEntriesController < Admin::BaseController
  impersonation :allowed
  allow_any_member
  before_action :require_access
  before_action :set_entry, only: %i[edit update destroy]

  def new
    @visit = visits.find_by_param!(params[:visit]) if params[:visit].present?
    @job = @visit&.job || jobs.find_by_param!(params[:job])
    @entry = TimeEntry.new(job: @job, visit: @visit || @job.visits.order(:scheduled_on, :id).first, user: (current_user unless office?),
                           job_line_item: TimeTracking.default_line(@job))
    @date = default_day(@entry.visit)
  end

  def create
    @visit = visits.find_by_param!(params.dig(:time_entry, :visit))
    @job = @visit.job
    user = office? ? person : current_user
    started, stopped = times(@visit)
    entry = TimeTracking.add!(@visit, user:, by: current_user, started_at: started, stopped_at: stopped, line: line(@job))
    redirect_back_to entry, notice: saved_notice(entry, "Time added.")
  rescue TimeTracking::Refused, ActiveRecord::RecordInvalid, ArgumentError => error
    @entry = TimeEntry.new(job: @job, visit: @visit, user:, job_line_item: chosen_line(@job), started_at: started, stopped_at: stopped)
    @date = form_date
    @error = message(error)
    render :new, status: :unprocessable_entity
  end

  def edit
    @job = @entry.job
    @date = @entry.started_at.in_time_zone(@entry.time_zone).to_date
  end

  def update
    @job = @entry.job
    started, stopped = times(@entry.visit, running: @entry.running?)
    TimeTracking.edit!(@entry, by: current_user, started_at: started, stopped_at: stopped, line: line(@job))
    redirect_back_to @entry, notice: saved_notice(@entry.reload, "Time changed.")
  rescue TimeTracking::Refused, ActiveRecord::RecordInvalid, ArgumentError => error
    @date = form_date
    @error = message(error)
    @entry.reload
    render :edit, status: :unprocessable_entity
  end

  def destroy
    TimeTracking.remove!(@entry, by: current_user)
    redirect_back_to @entry, notice: "Time removed. It stays in the history."
  rescue TimeTracking::Refused => error
    redirect_back_to @entry, alert: error.message
  end

  private

  def office? = can?(:office)

  def require_access
    deny!(:field_work, "can't track time") unless office? || can?(:field_work)
  end

  # Office: the business's jobs and visits. A member: only visits they go on.
  def visits
    office? ? Visit.all : Visit.joins(:assignments).where(visit_assignments: { user_id: current_user.id })
  end

  def jobs = office? ? Job.all : Job.where(id: visits.select(:job_id))

  def set_entry
    scope = office? ? TimeEntry.all : TimeEntry.where(user_id: current_user.id, visit_id: visits.select(:id))
    @entry = scope.includes(:visit, :job, :user).find_by_param!(params[:id])
  end

  def person
    id = params.dig(:time_entry, :user_id).to_s
    current_business.business_users.find_by!(user_id: id).user
  rescue ActiveRecord::RecordNotFound
    raise TimeTracking::Refused, "Choose who did the work."
  end

  def line(job)
    id = params.dig(:time_entry, :job_line_item_id).to_s
    return nil if id.empty?

    TimeTracking.hourly_lines(job).find { _1.id.to_s == id } or raise TimeTracking::Refused, "Choose one of the job's hourly items."
  end

  def chosen_line(job) = TimeTracking.hourly_lines(job).find { _1.id.to_s == params.dig(:time_entry, :job_line_item_id).to_s }

  # #643: the day the visit started, else its date, never a day still to come: a visit worked early
  # (Start anyway) has its time today, and a later day would only be refused as in the future.
  def default_day(visit)
    today = current_business.today
    return today unless visit

    visit.started_at&.in_time_zone(visit.time_zone)&.to_date || [ visit.scheduled_on, today ].min
  end

  def form_date
    Date.iso8601(params.dig(:time_entry, :date).to_s)
  rescue Date::Error
    current_business.today
  end

  # The date and clock times typed, in the visit's zone. A stop earlier than the start is the next
  # day; a running timer's stop may stay empty.
  def times(visit, running: false)
    zone = visit.time_zone
    date = Date.iso8601(params.dig(:time_entry, :date).to_s)
    from, to = %i[start stop].map { params.dig(:time_entry, _1).to_s.strip }
    raise TimeTracking::Refused, "Type when it started, like 9:00." unless from.match?(/\A\d{1,2}:\d{2}\z/)
    return [ zone.parse("#{date} #{from}"), nil ] if running && to.empty?
    raise TimeTracking::Refused, "Type when it stopped, like 12:30." unless to.match?(/\A\d{1,2}:\d{2}\z/)

    started = zone.parse("#{date} #{from}")
    stopped = zone.parse("#{date} #{to}")
    stopped += 1.day if stopped < started
    [ started, stopped ]
  rescue Date::Error
    raise TimeTracking::Refused, "Choose the day."
  end

  def message(error) = error.message.delete_prefix("Validation failed: ")

  def saved_notice(entry, notice)
    overlaps = TimeTracking.overlaps(entry)
    overlaps.any? ? "#{notice} It overlaps #{overlaps.one? ? "another entry" : "#{overlaps.size} other entries"} for #{entry.user.first_name.presence || entry.user.full_name}: check the times." : notice
  end

  # Back where the change was made: the job page for office access, else the visit in My day.
  def redirect_back_to(entry, **flash)
    path = office? && params[:back] != "visit" ? admin_job_path(entry.job, anchor: "job-time") : admin_my_visit_path(entry.visit, anchor: "visit-time")
    redirect_to path, **flash
  end
end
