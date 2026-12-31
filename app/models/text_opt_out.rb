# NTF-06: a number that asked us to stop. It counts for every business, because clients see one
# number (ADR 0036). Only a START from that phone undoes it; nothing in the app does.
class TextOptOut < ApplicationRecord
  self.filter_attributes += %i[number]

  scope :active, -> { where(opted_in_at: nil) }

  def self.stopped?(number) = active.exists?(number:)

  # When the latest of these numbers stopped, if any still has.
  def self.stopped_at(numbers) = active.where(number: numbers).maximum(:opted_out_at)

  # True when this is what stopped it (false: it was stopped already). Texts still queued to the
  # number are dropped, from every business. It waits for the sender to finish choosing a text
  # (never for the gateway), so nothing chosen after this goes to the number. at: when they sent it.
  def self.stop!(number, keyword:, at: Time.current)
    transaction do
      connection.execute("SELECT pg_advisory_xact_lock(#{TextSender::LOCK})")
      insert({ number:, keyword:, opted_out_at: at, opted_in_at: at }, unique_by: :number)
      record = lock.find_by!(number:)
      changed = record.opted_in_at.present?
      record.update!(keyword:, opted_out_at: [ record.opted_out_at, at ].max, opted_in_at: nil)
      TextMessage.waiting_for(number).find_each { _1.not_sent!("stopped") }
      changed
    end
  end

  # True when the number had stopped texts and now gets them again. A START sent before the STOP (one
  # the webhook missed, found in the inbox later) doesn't undo it.
  def self.start!(number, at: Time.current)
    active.where(number:, opted_out_at: ..at).update_all(opted_in_at: at, updated_at: Time.current).positive?
  end
end
