# JOB-11: my timer on one of my visits: Start (counting towards the hourly item chosen, if the job
# has several) and Stop. A start made without signal keeps how long ago it was tapped (`at` and
# `sent`, the phone's clock, up to 24 hours back). Someone else's visit is "not found".
class Admin::MyVisitTimersController < Admin::BaseController
  impersonation :allowed
  requires_permission :field_work
  before_action :set_visit

  def create
    line = TimeTracking.hourly_lines(@visit.job).find { _1.id.to_s == params[:line].to_s } if params[:line].present?
    TimeTracking.start!(@visit, user: current_user, line:, at: params[:at], sent: params[:sent])
    redirect_to admin_my_visit_path(@visit, anchor: "visit-time"), notice: "Timer started."
  rescue TimeTracking::Refused, ActiveRecord::RecordInvalid => error
    redirect_to admin_my_visit_path(@visit, anchor: "visit-time"), alert: error.message.delete_prefix("Validation failed: ")
  end

  def destroy
    entry = TimeEntry.running.find_by(user_id: current_user.id, visit_id: @visit.id)
    return redirect_to(admin_my_visit_path(@visit, anchor: "visit-time"), alert: "Your timer isn't running.") unless entry

    TimeTracking.stop!(entry, by: current_user)
    redirect_to (params[:back] == "day" ? admin_my_day_path : admin_my_visit_path(@visit, anchor: "visit-time")),
                notice: "Timer stopped: #{TimeTracking.duration_label(entry.reload.seconds)}."
  rescue TimeTracking::Refused => error
    redirect_to admin_my_visit_path(@visit, anchor: "visit-time"), alert: error.message
  end

  private

  def set_visit
    @visit = Visit.joins(:assignments).where(visit_assignments: { user_id: current_user.id }).includes(job: :line_items).find_by_param!(params[:my_visit_id])
  end
end
