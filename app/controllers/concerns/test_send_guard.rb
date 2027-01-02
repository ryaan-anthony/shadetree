# #618: a test client's quotes and invoices go only to the member it is, at their sign-in email:
# no other address, no CC and no link to hand out. Checked on the server, whatever the form sent.
#
#   include TestSendGuard
#   before_action -> { refuse_test_send_elsewhere(@quote, :quote_send, new_admin_quote_send_path(@quote)) }, only: :create
module TestSendGuard
  extend ActiveSupport::Concern

  included do
    helper_method :test_send?
  end

  private

  def test_send?(document) = document.client.test_client?

  def refuse_test_send_elsewhere(document, scope, back)
    return unless test_send?(document)

    problem = if !TestClient.mine?(document.client, current_user)
      "This test client is another member's. Only they can send to it."
    elsif params[:channel].in?(%w[link text])
      "A test goes to your own inbox, so there's no link to send."
    elsif !params.dig(scope, :to).to_s.strip.casecmp?(current_user.email) || params.dig(scope, :cc).present?
      "A test goes only to your own sign-in email, #{current_user.email}, without CC."
    end
    redirect_to back, alert: problem if problem
  end
end
