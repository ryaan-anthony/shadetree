# #618 (ACC-05): "Try it on yourself". Makes a test quote (or, with Quotes off, a test invoice) for
# a client that is the member themselves, then opens the normal send page with their sign-in email
# filled in: the send, its plan usage and the client link are the real ones. Archiving the test
# client (and its quotes) is one click from its page or the checklist.
class Admin::TestSendsController < Admin::BaseController
  impersonation :read_only # support viewing as a member doesn't send test emails to them
  requires_permission :office

  # A test quote: a copy of the quote about to be sent (from its send page, `like`), else one
  # made from the business's prices. Only while Quotes are on (#621).
  def quote
    return redirect_to(admin_root_path, alert: "Quotes are switched off in How you work.") unless current_business.quotes_on?

    like = Quote.drafts.find_by(uid: params[:like].to_s) if params[:like].present?
    quote = TestClient.quote!(current_user, like:)
    redirect_to new_admin_quote_send_path(quote, from: "setup"), notice: sent_to_you("quote", "approve it")
  end

  # With Quotes off, the checklist's steps in order: a test job booked for today, and its invoice
  # ready to send. Paying online is only promised when the business takes card payments.
  def invoice
    invoice = TestClient.invoice!(current_user)
    action = current_business.accepts_online_payments? ? "pay it online, then come back and see it recorded" : "see what they get, then record a payment"
    redirect_to new_admin_invoice_send_path(invoice, from: "setup"),
                notice: "We made a test job for today, marked it done and invoiced it. #{sent_to_you("invoice", action)}"
  end

  # Archives a test client and its quotes, in one click; never a real client.
  def archive
    client = Client.test_clients.find_by_param!(params[:client_id])
    done = TestClient.archive!(client, by: current_user)
    put_away = [ ("#{helpers.pluralize(done[:archived], "quote")} archived" if done[:archived].positive?),
                 ("#{helpers.pluralize(done[:deleted], "draft")} deleted" if done[:deleted].positive?) ].compact
    redirect_back_or_to admin_clients_path,
                        notice: "Test client archived#{" (#{put_away.join(", ")})" if put_away.any?}. It's under Archived if you need it."
  end

  private

  def sent_to_you(noun, action) =
    "This test #{noun} is for you, at #{current_user.email}. Send it, then open the email and #{action} the way a client would."
end
