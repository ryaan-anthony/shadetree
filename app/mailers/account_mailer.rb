# ACC-06: confirming an account deletion, sent to the address the account had (it's gone from
# the account itself by the time this goes out).
class AccountMailer < ApplicationMailer
  def deleted
    @first_name = params[:first_name]
    mail to: params[:email], subject: "Your Shadetree account is deleted"
  end

  # ACC-10: Google sign-in was added to an account, so the person knows and can undo it.
  def google_linked
    @user = params[:user]
    mail to: @user.email, subject: "Google sign-in was added to your Shadetree account"
  end

  # ACC-10: proving an account is yours before Google sign-in is added to it (an address Google
  # isn't the authority for). The link works in the browser that asked, for 30 minutes.
  def google_link_confirmation
    @user = params[:user]
    @url = params[:url]
    mail to: @user.email, subject: "Add Google sign-in to your Shadetree account"
  end
end
