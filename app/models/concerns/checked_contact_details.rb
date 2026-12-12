# #673: the email and phone a business (or a location) shows clients. The email can't be a
# Shadetree address or a brand's (BrandBlocklist.email_match), and the phone is checked like a
# client's. Both only when they change, so one saved before the check doesn't block other edits.
#
# The email reaches clients (shown, and used as Reply-To) only once it's confirmed by the link
# ContactEmailConfirmation sends to it (owner, D3), or when it's the owner's own confirmed sign-in
# email. The confirmed address is kept, so changing the email needs a new confirmation.
module CheckedContactDetails
  extend ActiveSupport::Concern

  included do
    validate :contact_details_checked
    before_save(if: :will_save_change_to_email?) { self.confirmed_email = email if owners_own_email? }
  end

  def email_confirmed? = email.present? && confirmed_email.to_s.casecmp?(email.to_s.strip)

  def confirm_email! = update_columns(confirmed_email: email, updated_at: Time.current)

  # The owner's confirmed sign-in email, or (for a location) the business's confirmed email.
  def owners_own_email?
    address = email.to_s.strip
    owner = is_a?(Business) ? self.owner : business&.owner
    return true if address.present? && owner&.confirmed? && owner.email.casecmp?(address)

    is_a?(Location) && business&.email_confirmed? && business.email.strip.casecmp?(address)
  end

  private

  def contact_details_checked
    brand = BrandBlocklist.email_match(email) if will_save_change_to_email?
    errors.add(:email, BrandBlocklist.email_message(brand)) if brand
    problem = ClientContactMethod.phone_problem(phone) if will_save_change_to_phone?
    errors.add(:phone, problem) if problem
  end
end
