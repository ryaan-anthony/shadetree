# NTF-09: a quote or invoice texted from the sender's own phone. Like getting the link (it's the same link,
# with the same checks), it marks the document sent, then opens the phone's messages app with the text
# filled in. Shadetree can't tell whether Send was tapped there, so the history says "Opened".
#
# The controller says what the document is (text_document), what to say (default_text), where the send page is
# (send_page), whose number it may go to (only_numbers_on_file?) and records the send (record_link_send).
module SendingByText
  extend ActiveSupport::Concern

  included do
    helper_method :by_text?, :text_offered?, :ready_text
  end

  private

  # No texts to a test client (it's the member themselves), nor to one marked "Don't text".
  def text_offered? = !text_document.client.test_client? && !text_document.client.no_texts?

  # Text comes first for a client with a phone and no email; otherwise email does.
  def by_text?
    return false unless text_offered?
    return params[:channel] == "text" if request.post? # the form that came back with something to fix
    params[:by].present? ? params[:by] == "text" : text_number.present? && text_document.client.emails.empty?
  end

  def text_number = text_document.client.primary_phone&.value

  def new_text_form = PhoneTextForm.new(to: helpers.phone_number(text_number), message: default_text)

  # The text just made, to open (once, by itself) and to open again or scan.
  def ready_text = @ready_text ||= flash[:phone_text]&.symbolize_keys

  def send_text
    return redirect_to(send_page, alert: "#{text_document.client.display_name} is marked \"Don't text\".") unless text_offered?

    @text = PhoneTextForm.new(params.expect(phone_text: %i[to message]))
    @text.errors.add(:to, "has to be a number on the client's record. Ask the office to text anyone else.") if @text.valid? && only_numbers_on_file? && !number_on_file?(@text.to)
    if @text.errors.any?
      @form = QuoteSendForm.new
      return render(:new, status: :unprocessable_content)
    end

    link = record_link_send(channel: "text", recipient: helpers.phone_number(@text.to))
    redirect_to send_page(by: "text", from: ("setup" if from_setup?)), flash: { phone_text: { to: @text.to, body: @text.body(helpers.client_link_url(link.token)) } }
  end

  def number_on_file?(number)
    text_document.client.phones.any? { helpers.phone_href(_1.value) == helpers.phone_href(number) }
  end

  def text_greeting
    me = current_user.first_name.presence
    "Hi #{text_document.client.greeting_name}, it's #{me || current_business.name}#{" from #{current_business.name}" if me}."
  end
end
