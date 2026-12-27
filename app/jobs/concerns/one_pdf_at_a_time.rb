# Jobs that make PDFs run one at a time (#773): the rest wait in the queue, not on a worker's thread,
# so email with no PDF isn't held up behind them, and a second job for the same document finds the
# first one's file. An email keeps the turn while it's sent, even when its PDF is already stored. When a download has Chrome, the job tries again shortly.
#
# A class whose jobs only sometimes make one overrides `makes_pdf?`.
module OnePdfAtATime
  extend ActiveSupport::Concern

  BUSY_WAIT = 10.seconds
  BUSY_ATTEMPTS = 60 # ten minutes and more
  # If a worker died holding the turn, the next one starts within a minute of this
  # (concurrency_maintenance_interval, config/queue.yml).
  TURN = 5.minutes

  included do
    # No key and no group: not limited.
    limits_concurrency to: 1, key: ->(*) { nil }, group: ->(*) { "pdf" if makes_pdf? }, duration: TURN
  end

  def makes_pdf? = true
end
