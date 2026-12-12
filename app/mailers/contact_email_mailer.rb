# #673: the link that confirms a business (or location) email before clients see it
# (ContactEmailConfirmation). Sent to that address, which may not have a Shadetree account.
class ContactEmailMailer < ApplicationMailer
  def confirm
    @business = params[:business]
    @location = params[:location]
    @email = params[:email]
    @sender = params[:sender]
    @url = contact_email_confirmation_url(params[:token])
    mail to: @email, subject: "Confirm #{@email} for #{@business.name}"
  end
end
