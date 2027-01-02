# NTF-09: each morning, the office of a business with texts waiting is told how many, with a link to the list.
# Hourly; each business is looked at once a day, the first run after 8 am its time (not after noon).
class TextsToSendNoticeJob < ApplicationJob
  HOURS = (8..11)

  queue_as :default

  def perform
    window = (Date.current - 1)..(Date.current + 2)
    ids = Tenancy.across_businesses(reason: "morning texts: which businesses may have some waiting") do
      Visit.where(scheduled_on: window, status: "scheduled", reminder_sent_at: nil).distinct.pluck(:business_id) |
        Visit.where.not(text_wanted_at: nil).where(scheduled_on: (Date.current - 1)..).distinct.pluck(:business_id) |
        Invoice.overdue(Date.current + 1).distinct.pluck(:business_id)
    end
    Business.where(id: ids).find_each do |business|
      next unless business.active?

      Tenancy.with_business(business) { tell_office(business) }
    rescue StandardError => e
      Rails.error.report(e, context: { business_id: business.id })
    end
  end

  private

  def tell_office(business)
    return unless HOURS.cover?(business.time_zone.now.hour)
    return if Business.where(id: business.id).where("texts_notice_on IS DISTINCT FROM ?", business.today).update_all(texts_notice_on: business.today).zero? # once a day, whichever run is first

    texts = TextsToSend.new(business)
    return if texts.empty?

    NotificationType.deliver("texts_to_send", business:, title: "#{count(texts.size, "text")} to send today", body: "#{summary(texts)}.",
                                              path: Rails.application.routes.url_helpers.admin_texts_to_send_path)
  end

  def summary(texts)
    [ [ texts.visit_changes, "visit update" ], [ texts.reminders, "visit reminder" ], [ texts.late_invoices, "late invoice" ] ]
      .filter_map { |some, what| count(some.size, what) if some.any? }.to_sentence
  end

  def count(number, what) = "#{number} #{what.pluralize(number)}"
end
