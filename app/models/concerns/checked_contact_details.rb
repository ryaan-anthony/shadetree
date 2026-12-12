# #673: the email and phone a business (or a location) shows clients. The email can't be a
# Shadetree address or a brand's (BrandBlocklist.email_match), and the phone is checked like a
# client's. Both only when they change, so one saved before the check doesn't block other edits.
module CheckedContactDetails
  extend ActiveSupport::Concern

  included do
    validate :contact_details_checked
  end

  private

  def contact_details_checked
    brand = BrandBlocklist.email_match(email) if will_save_change_to_email?
    errors.add(:email, BrandBlocklist.email_message(brand)) if brand
    problem = ClientContactMethod.phone_problem(phone) if will_save_change_to_phone?
    errors.add(:phone, problem) if problem
  end
end
