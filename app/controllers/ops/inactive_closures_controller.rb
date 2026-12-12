# BIL-08 (#626): Free businesses due to be closed after 6 months without activity, soonest first.
# Operators can postpone a closing by 30 days (reminders go again before the new date) or call it
# off (the business stays, its Owners are told, and its 6 months start again). Each needs a reason
# and a fresh code, and is audited.
class Ops::InactiveClosuresController < Ops::BaseController
  LIMIT = 500

  before_action :require_recent_verification, except: :index
  before_action :set_business, except: :index

  def index
    scope = Business.where.not(inactivity_closes_at: nil)
    @total = scope.count
    @businesses = scope.includes(:owner).order(:inactivity_closes_at, :id).limit(LIMIT).to_a
    @last_activity = Business.where(id: @businesses.map(&:id)).pluck(:id, Arel.sql(InactiveClosure::LAST_ACTIVITY_SQL)).to_h
  end

  # Postpone.
  def update
    return unless with_reason

    InactiveClosure.postpone!(@business, operator: current_user, reason:, request:)
    redirect_to ops_inactive_closures_path, notice: "#{@business.name} now closes on #{InactiveClosure.closes_on(@business).to_fs(:long)}."
  rescue InactiveClosure::NotScheduled
    not_scheduled
  end

  # Call it off.
  def destroy
    return unless with_reason

    InactiveClosure.cancel!(@business, operator: current_user, reason:, request:)
    redirect_to ops_inactive_closures_path, notice: "#{@business.name} stays open. Its owners have been emailed."
  rescue InactiveClosure::NotScheduled
    not_scheduled
  end

  private

  def set_business = @business = Business.find_by(uid: params[:id].to_s) || not_scheduled(gone: true)
  def reason = params[:reason].to_s.strip.first(500)

  # Called off (someone used it), or already being closed, since the page was loaded.
  def not_scheduled(gone: false)
    message = if gone then "That business has been closed."
    elsif InactiveClosure.closing?(@business.reload) then "#{@business.name} is being closed now."
    else "#{@business.name} isn't due to be closed any more."
    end
    redirect_to ops_inactive_closures_path, alert: message
  end

  def with_reason
    if !InactiveClosure.scheduled?(@business) || InactiveClosure.closing?(@business) then not_scheduled
    elsif reason.blank? then redirect_to ops_inactive_closures_path, alert: "Give a reason."
    else return true
    end
    false
  end
end
