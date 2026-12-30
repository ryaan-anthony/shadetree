# An email address or phone number for a client (CLI-01). `normalized` is the form used to
# match duplicates and search: emails lowercased, phones reduced to digits.
class ClientContactMethod < ApplicationRecord
  include BusinessOwned

  KINDS = %w[email phone].freeze
  MIN_PHONE_DIGITS = 7
  MAX_PHONE_DIGITS = 15 # E.164

  belongs_to :client, inverse_of: :contact_methods

  normalizes :value, with: ->(value) { value.to_s.strip }
  normalizes :label, with: ->(value) { value.to_s.squish.presence }

  # Keep the client's search digest current (CLI-02); queued once per transaction.
  after_save { client&.queue_search_refresh }
  after_destroy { client&.queue_search_refresh unless destroyed_by_association }

  # NTF-07: a yes to texts is for one number. Changed or removed, whoever has it now is asked again.
  after_update { TextConsent.number_gone!(client, normalized_before_last_save) if saved_change_to_normalized? && kind_before_last_save == "phone" && !still_theirs?(normalized_before_last_save) }
  after_destroy { TextConsent.number_gone!(client, normalized) if phone? && !destroyed_by_association && !still_theirs?(normalized) }

  before_validation { self.business ||= client&.business }
  before_validation { self.normalized = self.class.normalize(kind, value) }
  before_validation { self.send_invoices = false unless email? } # #656: invoices go to an email
  # The bounce flag follows the address (NTF-01): a new or changed address is flagged if the
  # business already suppressed it, and otherwise starts clean.
  before_save :match_suppression, if: :will_save_change_to_normalized?

  validates :kind, inclusion: { in: KINDS }
  validates :value, presence: true, length: { maximum: 254 }
  validates :label, length: { maximum: 30 }
  validates :value, format: { with: URI::MailTo::EMAIL_REGEXP, message: "isn't an email address" }, if: :email?, allow_blank: true
  validate :phone_has_enough_digits, if: :phone?

  def self.normalize(kind, value)
    value = value.to_s.strip
    return if value.empty?

    case kind.to_s
    when "email" then value.downcase
    when "phone"
      digits = value.gsub(/\D/, "")
      # A leading 1 on an 11-digit number is the North American country code: drop it so
      # "+1 (555) 010-0100" and "555-010-0100" match.
      digits.length == 11 && digits.start_with?("1") ? digits[1..] : digits.presence
    end
  end

  def email? = kind == "email"

  def match_suppression
    suppression = EmailSuppression.for(normalized) if email?
    self.undeliverable_at = suppression && (undeliverable_at || Time.current)
    self.undeliverable_reason = suppression&.reason
  end
  def undeliverable? = undeliverable_at.present?
  def phone? = kind == "phone"

  # tel: and mailto: links. Phones keep a leading + so international numbers dial correctly.
  def href
    email? ? "mailto:#{value}" : "tel:#{value.start_with?("+") ? "+" : ""}#{value.gsub(/\D/, "")}"
  end

  private

  # The same number on another of their rows.
  def still_theirs?(number) = self.class.where(client_id:, kind: "phone", normalized: number).where.not(id:).exists?

  def phone_has_enough_digits
    problem = self.class.phone_problem(value)
    errors.add(:value, problem) if problem
  end

  public

  # What's wrong with a phone number, or nil. #673: business and location phones use it too.
  def self.phone_problem(value)
    digits = value.to_s.gsub(/\D/, "").length
    return if value.blank? || digits.between?(MIN_PHONE_DIGITS, MAX_PHONE_DIGITS)

    "needs #{MIN_PHONE_DIGITS} to #{MAX_PHONE_DIGITS} digits"
  end
end
