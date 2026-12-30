# NTF-06: a number that asked us to stop. It counts for every business, because clients see one
# number (ADR 0036). Only a START from that phone undoes it; nothing in the app does.
class TextOptOut < ApplicationRecord
  self.filter_attributes += %i[number]

  scope :active, -> { where(opted_in_at: nil) }

  def self.stopped?(number) = active.exists?(number:)

  # True when this is what stopped it (false: it was stopped already). Texts still queued to the
  # number are dropped, from every business.
  def self.stop!(number, keyword:)
    transaction do
      insert({ number:, keyword:, opted_out_at: Time.current, opted_in_at: Time.current }, unique_by: :number)
      record = lock.find_by!(number:)
      changed = record.opted_in_at.present?
      record.update!(keyword:, opted_out_at: Time.current, opted_in_at: nil) if changed
      TextMessage.waiting_for(number).find_each { _1.not_sent!("stopped") }
      changed
    end
  end

  # True when the number had stopped texts and now gets them again.
  def self.start!(number) = active.where(number:).update_all(opted_in_at: Time.current, updated_at: Time.current).positive?
end
