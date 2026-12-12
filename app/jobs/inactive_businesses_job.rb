# BIL-08 (#626): every hour, Free businesses nobody has used for 6 months get their closure
# notice (at 9 am on their own clock), reminders 7 days and 1 day before, and are closed on the
# date; activity since the notice calls it off. Each business is checked under its lock and every
# step records itself, so running this again (or twice at once) sends and deletes nothing twice.
# One failing doesn't stop the rest.
class InactiveBusinessesJob < ApplicationJob
  queue_as :default

  def perform
    InactiveClosure.due_ids.each do |id|
      business = Business.find_by(id:) or next
      InactiveClosure.check!(business)
    rescue ActiveRecord::RecordNotFound
      next # closed by an overlapping run
    rescue StandardError => error
      Rails.error.report(error, context: { business_id: id })
    end
  end
end
