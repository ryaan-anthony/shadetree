# #673 (owner, D3, 2026-12-12): a business email (or a location's) is shown to clients and used as
# Reply-To only once someone at that address confirms it, so a business can't put a stranger's
# address (or a bank's) on its quotes. Saving a new email sends a link to it; until it's
# confirmed, clients see the owner's confirmed sign-in email (Business#contact_email). Saving your
# own confirmed sign-in email needs no link.
#
# The link is signed, names the business (and location) and the address, and works for 3 days
# and only while that address is still the one saved. A business can have a few links sent a day,
# so the form can't be used to email strangers.
module ContactEmailConfirmation
  LIFETIME = 3.days
  PER_DAY = 5

  def self.verifier = Rails.application.message_verifier("contact_email_confirmation")

  # After an email is saved: :confirmed (the saver's own sign-in email), :sent (a link went to
  # it), :too_many (not sent: too many today) or nil (nothing to confirm).
  def self.request(record, by:)
    return if record.email.blank? || record.email_confirmed?

    if by&.confirmed? && by.email.casecmp?(record.email.strip)
      record.confirm_email!
      return :confirmed
    end
    business = record.is_a?(Location) ? record.business : record
    return :too_many if Rails.cache.increment("contact-email-confirmations/#{business.id}", 1, expires_in: 1.day).to_i > PER_DAY

    ContactEmailMailer.with(business:, location: (record if record.is_a?(Location)), email: record.email, sender: by, token: token(record)).confirm.deliver_later
    :sent
  end

  def self.token(record)
    business = record.is_a?(Location) ? record.business : record
    data = { "b" => business.uid, "l" => (record.uid if record.is_a?(Location)), "e" => record.email.to_s.strip.downcase }
    verifier.generate(data, purpose: :confirm, expires_in: LIFETIME)
  end

  # The business or location a link confirms, while the address is still the one saved; else nil.
  def self.find(token)
    data = verifier.verified(token.to_s, purpose: :confirm) or return
    business = Business.find_by(uid: data["b"].to_s) or return
    record = data["l"] ? Tenancy.with_business(business) { Location.find_by(uid: data["l"].to_s) } : business
    record if record&.email.to_s.strip.casecmp?(data["e"].to_s)
  rescue ActiveSupport::MessageVerifier::InvalidSignature
    nil
  end

  # What the settings page says after a save.
  def self.notice(result, email)
    case result
    when :sent then "We emailed a link to #{email}. Clients see it once it's confirmed."
    when :too_many then "We've sent a lot of confirmation links today, so none went to #{email}. Try again tomorrow."
    end
  end
end
