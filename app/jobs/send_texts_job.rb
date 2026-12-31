# NTF-06: sends the next queued text (TextSender), then comes back for the one after it when the
# pace allows. Queued by each new text, and every minute (config/recurring.yml) in case that was lost.
class SendTextsJob < ApplicationJob
  queue_as :default

  NEXT = "texts/next_run"

  # One run is waiting at a time, however many texts are queued.
  # A wait past a minute is left to the schedule, so an urgent text isn't held behind a retry's wait.
  def self.soon(wait = 0)
    return if wait > 1.minute
    return unless Rails.cache.write(NEXT, true, unless_exist: true, expires_in: wait.seconds + 1.minute)

    wait.zero? ? perform_later : set(wait: wait.seconds).perform_later
  end

  def perform
    Rails.cache.delete(NEXT)
    wait = TextSender.send_next
    self.class.soon(wait) if wait
  end
end
