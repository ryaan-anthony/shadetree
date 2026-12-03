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

  # A time zone change, before it's saved: what it moves, read from the place as saved (so times
  # show in the old zone), with the zones for the review's "after saving" times.
  def review_zone_change?(saved, from:, to:)
    booked = BookedVisits.new(saved)
    @zone_change = [ from, to ]
    @follow_ups = booked.clock_follow_ups
    review_booked_visits?(booked.clock)
  end

  # Saves a time zone change only if the saved zone is still the one the form changed from (the row
  # locked meanwhile), so a double press or two tabs can't move visits twice. False when it moved on.
  def save_zone_change(record)
    record.class.transaction do
      next :stale if record.will_save_change_to_timezone? && record.class.where(id: record.id).lock.pick(:timezone).to_s != record.timezone_was.to_s

      yield
    end
  end

  def booked_visits_digest = Admin::VisitsController.digest(@booked_visits.map { "#{_1.id}:#{_1.lock_version}" })
end
