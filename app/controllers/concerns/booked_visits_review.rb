# #584: before saving a change that touches booked visits (a closure, the weekly hours, a time
# zone), the form comes back once listing them (admin/shared/booked_visits_review); saving again
# with the same list confirmed goes ahead. A visit booked or moved meanwhile shows the list again.
module BookedVisitsReview
  extend ActiveSupport::Concern

  included do
    helper_method :booked_visits_digest
  end

  private

  # Whether to show the visits first: some are touched and this exact list wasn't confirmed.
  def review_booked_visits?(visits)
    @booked_visits = visits
    visits.any? && params[:confirm_visits] != booked_visits_digest
  end

  def booked_visits_digest = Admin::VisitsController.digest(@booked_visits.map { "#{_1.id}:#{_1.lock_version}" })
end
