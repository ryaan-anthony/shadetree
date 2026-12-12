# #580: a client's report that an email or page sent through Shadetree looks wrong (a business
# posing as a bank or PayPal, a fake "Pay now" link). Every client email and client page ends
# with "Sent using Shadetree. Report this email" (or page), linking to a small public form; the
# link carries a signed token naming the business, and the document and email it came from. The
# report is an ops item (Ops::SendReviewsController), seen by operators only, never by the
# business. Platform-level, like ContactMessage: it isn't the business's data, so it isn't
# BusinessOwned; the business's deletion deletes its reports.
class AbuseReport < ApplicationRecord
  SOURCES = %w[email page].freeze
  NOTE_MAX = 2_000
  # A report link works this long after the email or page that carries it was made.
  LINK_LIFETIME = 90.days
  DOCUMENT_TYPES = %w[Quote Invoice Job ServiceRequest].freeze

  belongs_to :business
  belongs_to :email_message, optional: true
  belongs_to :handled_by, class_name: "User", optional: true

  normalizes :note, with: ->(text) { text.to_s.strip }
  normalizes :reporter_email, with: ->(email) { email.to_s.strip.downcase.presence }

  before_validation { self.uid ||= SecureRandom.base58(BusinessOwned::UID_LENGTH) }
  validates :source, inclusion: { in: SOURCES }
  validates :document_type, inclusion: { in: DOCUMENT_TYPES }, allow_nil: true
  validates :note, presence: { message: "Tell us what looks wrong." }, length: { maximum: NOTE_MAX }
  validates :reporter_email, format: { with: URI::MailTo::EMAIL_REGEXP, message: "doesn't look like an email address" }, length: { maximum: 254 }, allow_nil: true

  scope :recent, -> { order(created_at: :desc, id: :desc) }
  scope :unhandled, -> { where(handled_at: nil) }

  # #673: unhandled reports about this many different emails or pages within the window hold the
  # business's client email for a check (as a rename does, #580). Two reports about one quote (its
  # email and its page) count once, so one client can't hold a business with one document.
  REVIEW_THRESHOLD = 2
  REVIEW_WINDOW = 30.days
  after_create_commit :hold_sends_after_reports

  def self.reported_items(business)
    unhandled.where(business:, created_at: REVIEW_WINDOW.ago..).pluck(:document_type, :document_id, :email_message_id, :id)
             .map { |type, document, email, id| document ? [ type, document ] : [ "EmailMessage", email || "report-#{id}" ] }.uniq.size
  end

  def to_param = uid
  def handled? = handled_at.present?

  # The document it's about, looked up across businesses (operators only).
  def document
    return unless document_type.in?(DOCUMENT_TYPES) && document_id

    Tenancy.across_businesses(reason: "abuse report document (#580)") { document_type.constantize.find_by(id: document_id) }
  end

  def self.verifier = Rails.application.message_verifier("abuse_report")

  # What a report link carries: the business, and the document and email it came from.
  def self.token(business:, source:, document: nil, email_message: nil)
    data = { "b" => business.uid, "s" => source }
    data["d"] = [ document.class.name, document.uid ] if document.respond_to?(:uid) && document.class.name.in?(DOCUMENT_TYPES) && document.persisted?
    data["e"] = email_message.uid if email_message&.persisted?
    verifier.generate(data, purpose: :report, expires_at: LINK_LIFETIME.from_now.end_of_day) # whole days: the same link all day
  end

  # A new report from a link's token, or nil when the token isn't one of ours.
  def self.from_token(token)
    data = verifier.verified(token.to_s, purpose: :report) or return
    business = Business.find_by(uid: data["b"].to_s) or return
    report = new(business:, source: data["s"].presence_in(SOURCES) || "page")
    Tenancy.with_business(business) do
      type, uid = data["d"]
      if type.in?(DOCUMENT_TYPES) && (document = type.constantize.find_by(uid: uid.to_s))
        report.document_type, report.document_id = type, document.id
      end
      report.email_message = EmailMessage.find_by(uid: data["e"].to_s) if data["e"]
    end
    report
  rescue ActiveSupport::MessageVerifier::InvalidSignature
    nil
  end

  # The business's name as the client saw it: the document's as sent (#581), else the current one.
  def shown_business_name
    doc = document
    return business.name unless doc.respond_to?(:details)

    Tenancy.with_business(business) { doc.details(live: false).business.name }
  end

  def document_label
    doc = document or return
    doc.try(:number) || doc.class.model_name.human
  end

  private

  def hold_sends_after_reports
    count = self.class.reported_items(business)
    business.request_send_review!(reason: "reports", detail: "#{count} reports from clients") if count >= REVIEW_THRESHOLD
  end
end
