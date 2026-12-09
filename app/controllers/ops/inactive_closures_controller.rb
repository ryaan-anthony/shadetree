# BIL-07 (#626): Free businesses due to be closed after 6 months without activity, soonest first.
# Operators can postpone a closing by 30 days (reminders go again before the new date) or call it
# off (the business stays, its Owners are told, and its 6 months start again). Each needs a reason
# and a fresh code, and is audited.
class Ops::InactiveClosuresController < Ops::BaseController
  before_action :require_recent_verification, except: :index
  before_action :set_business, except: :index

  def index
    @businesses = Business.where.not(inactivity_closes_at: nil).includes(:owner).order(:inactivity_closes_at, :id).limit(500).to_a
    @last_activity = Business.where(id: @businesses.map(&:id)).pluck(:id, Arel.sql(InactiveClosure::LAST_ACTIVITY_SQL)).to_h
  end

  # Postpone.
  def update
    return unless with_reason

    InactiveClosure.postpone!(@business, operator: current_user, reason:, request:)
    redirect_to ops_inactive_closures_path, notice: "#{@business.name} now closes on #{InactiveClosure.closes_on(@business).to_fs(:long)}."
  end

  # Call it off.
  def destroy
    return unless with_reason

    InactiveClosure.cancel!(@business, operator: current_user, reason:, request:)
    redirect_to ops_inactive_closures_path, notice: "#{@business.name} stays open. Its owners have been emailed."
  end

  private

  def set_business = @business = Business.find_by!(uid: params[:id].to_s)
  def reason = params[:reason].to_s.strip.first(500)

  def with_reason
    alert = if !InactiveClosure.scheduled?(@business) then "#{@business.name} isn't due to be closed."
    elsif reason.blank? then "Give a reason."
    end
    redirect_to(ops_inactive_closures_path, alert:) if alert
    alert.nil?
  end
end
