# Closures (CAT-06): holidays, vacation and part-days, listed on the hours tab. CAT-07: a new
# closure is for the location the hours tab was showing (?location=<uid>), else the main one.
#
# #584: a closure over booked visits lists them before it's saved; afterwards the hours page lists
# the visits booked when closed, each with "Ask to reschedule" (nothing is sent automatically).
class Admin::ClosuresController < Admin::BaseController
  include BookedVisitsReview
  # OPS-03: what support may do while viewing as a member
  impersonation :allowed
  requires_permission :business_settings
  before_action :set_closure, only: %i[edit update destroy]

  def new
    @closure = Closure.new(starts_on: current_business.today, location: chosen_location)
  end

  def create
    @closure = Closure.new(closure_params.merge(location: chosen_location))
    return render(:new, status: :unprocessable_content) if @closure.valid? && review_booked_visits?(touched_visits)

    if @closure.save
      redirect_to hours_path, notice: "Closure added: #{@closure.reason}.#{visits_note}"
    else
      render :new, status: :unprocessable_content
    end
  end

  def edit; end

  def update
    @closure.assign_attributes(closure_params)
    return render(:edit, status: :unprocessable_content) if @closure.valid? && review_booked_visits?(touched_visits)

    if @closure.save
      redirect_to hours_path, notice: "Closure saved: #{@closure.reason}.#{visits_note}"
    else
      render :edit, status: :unprocessable_content
    end
  end

  def destroy
    @closure.destroy!
    redirect_to hours_path, notice: "Closure removed: #{@closure.reason}."
  end

  private

  # The visits it covers that it didn't already cover as saved (an edit to the reason asks nothing).
  def touched_visits
    booked = BookedVisits.new(@closure.location || current_business)
    saved = Closure.find(@closure.id) if @closure.persisted?
    booked.closure(@closure) - (saved ? booked.closure(saved) : [])
  end

  def visits_note
    count = @booked_visits&.size.to_i
    " #{count == 1 ? "1 booked visit is" : "#{count} booked visits are"} then: they're listed below." if count.positive?
  end

  def chosen_location = (Location.where(primary: false).find_by_param!(params[:location]) if params[:location].present?)

  helper_method def hours_path = admin_hours_path(location: @closure&.location)

  def set_closure = @closure = Closure.find_by_param!(params[:id])

  def closure_params = params.require(:closure).permit(:reason, :starts_on, :ends_on, :part_of_day, :start_time, :end_time, :repeats_yearly)
end
