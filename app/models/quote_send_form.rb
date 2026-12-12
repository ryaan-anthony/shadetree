# What staff fill in to email a quote (QTE-04) or an invoice (PAY-02): recipient, optional CC, subject and message.
class QuoteSendForm
  include ActiveModel::Model
  include ActiveModel::Attributes

  MAX_CC = 3
  # #488: the document's own note (up to 5,000) above a template (up to 5,000), a blank line between.
  MAX_MESSAGE = 10_002
  EMAIL = URI::MailTo::EMAIL_REGEXP

  attribute :to, :string
  attribute :cc, :string
  attribute :subject, :string
  attribute :message, :string

  validates :to, presence: { message: "is needed: add the client's email address" }
  validates :subject, presence: true, length: { maximum: 200 }
  validates :message, length: { maximum: MAX_MESSAGE }
  validate :addresses_are_valid
  validate :recipient_not_suppressed

  def to = super.to_s.strip.presence
  # #673: at most MAX_CC addresses for every business (owner, D3); the same one twice counts once.
  def cc_list = cc.to_s.split(/[,;\s]+/).map(&:strip).compact_blank.uniq(&:downcase)
  def cc_header = cc_list.join(", ").presence

  private

  def addresses_are_valid
    errors.add(:to, "isn't a valid email address") if to && !to.match?(EMAIL)
    invalid = cc_list.reject { _1.match?(EMAIL) }
    errors.add(:cc, "has an address that isn't valid: #{invalid.first}") if invalid.any?
    errors.add(:cc, "can have up to #{MAX_CC} addresses") if cc_list.size > MAX_CC
  end

  def recipient_not_suppressed
    if to && EmailSuppression.suppressed?(to)
      errors.add(:to, "was refused by the mail server before. Check the address, or mark it as working on the client's page")
    end
    refused = cc_list.find { EmailSuppression.suppressed?(_1) }
    errors.add(:cc, "includes #{refused}, which the mail server refused before") if refused
  end
end
