# NTF-06: one text a business sends a client, and what became of it. Queue it and TextSender does
# the rest, in the background:
#
#   TextMessage.queue!(to: "215-555-0100", kind: "visit_reminder", body: "…", related: visit, client:)
#
# It always returns the record. One that can't go (the number stopped, texts are off) is there as
# not_sent with its reason, so the caller can fall back to email (NTF-09). The gateway never says a
# text arrived, so nothing here does either: "sent" means the gateway took it.
class TextMessage < ApplicationRecord
  include BusinessOwned

  self.filter_attributes += %i[number body]

  STATUSES = %w[queued sending sent not_sent].freeze
  MAX_LENGTH = 1000
  EXPIRES_IN = 24.hours

  # Kinds the features on top send. Lower goes first: replies and "On my way" don't wait behind reminders.
  URGENT = 1
  NORMAL = 5
  # Our own answers to STOP, START and HELP. They go to someone who stopped, and when their business
  # is switched off.
  AUTOMATIC = %w[stop_confirmation start_confirmation help].freeze

  REASONS = {
    "stopped" => "They replied STOP, so no business here can text them.",
    "invalid_number" => "This isn't a US or Canadian number that gets texts.",
    "off_for_business" => "Texts are switched off for this business.",
    "suspended" => "The business is suspended.",
    "not_on_test_list" => "This test site only texts numbers on its approved list.",
    "not_set_up" => "Text messages aren't set up here.",
    "expired" => "It waited too long to be worth sending.",
    "gateway_down" => "The text gateway couldn't be reached.",
    "refused" => "The gateway wouldn't send to this number.",
    "uncertain" => "It may not have gone out. It wasn't sent again, so nobody gets it twice."
  }.freeze

  belongs_to_business_record :client, optional: true
  belongs_to :related, polymorphic: true, optional: true

  normalizes :body, with: ->(body) { body.to_s.delete("\u0000").strip }

  validates :kind, presence: true
  validates :body, presence: true, length: { maximum: MAX_LENGTH }
  validates :status, inclusion: { in: STATUSES }
  validates :reason, inclusion: { in: REASONS.keys }, allow_nil: true

  before_validation(on: :create) { self.expires_at ||= EXPIRES_IN.from_now }
  after_create_commit { SendTextsJob.soon if queued? }

  scope :queued, -> { where(status: "queued") }
  # Counted against the day's limit: all that went out, or may have.
  scope :went_out, -> { where(status: %w[sending sent]).or(where(reason: "uncertain")) }

  def self.waiting_for(number) = across { unscoped.queued.where(number:) }
  def self.texted?(number) = across { unscoped.exists?(number:, status: %w[sending sent]) }
  def self.across(&) = Tenancy.across_businesses(reason: "NTF-06: texts share one gateway and number", &)

  def self.queue!(to:, kind:, body:, business: Current.business, client: nil, related: nil, priority: NORMAL, expires_in: EXPIRES_IN)
    number = TextNumber.normalize(to)
    text = new(business:, client:, related:, kind:, body:, priority:, number: number || to.to_s.gsub(/\D/, "").first(20), expires_at: expires_in.from_now)
    if (reason = number ? text.refusal : "invalid_number")
      text.assign_attributes(status: "not_sent", reason:, failed_at: Time.current)
    end
    text.save!
    text
  end

  def queued? = status == "queued"
  def sent? = status == "sent"
  def not_sent? = status == "not_sent"
  def automatic? = kind.in?(AUTOMATIC)
  def reason_label = REASONS[reason]

  # Why it can't be sent, or nil. Asked when it's queued, and again just before it goes.
  def refusal
    return "not_set_up" unless TextGateway.configured?
    return "not_on_test_list" unless TextGateway.allowed?(number)
    return if automatic?
    return "suspended" if business.suspended?
    return "off_for_business" if business.texts_paused_at?

    "stopped" if TextOptOut.stopped?(number)
  end

  def sent!(parts: nil) = finish!(status: "sent", sent_at: Time.current, parts:, reason: nil, error_code: nil)
  def not_sent!(reason, code: nil) = finish!(status: "not_sent", failed_at: Time.current, reason:, error_code: code)
  def retry_at!(time, code: nil) = finish!(status: "queued", next_attempt_at: time, error_code: code)

  private

  # Bookkeeping for texts of any business, so it runs as the text's own.
  def finish!(**attributes) = Tenancy.with_business(business) { update!(**attributes) }
end
