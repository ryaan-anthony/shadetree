# The base for every client-facing email (NTF-01, ADR 0017). Subclasses (QuoteMailer,
# InvoiceMailer, …) build messages with #client_mail and are sent with .send_later:
#
#   QuoteMailer.send_later(:sent, business:, to: "maria@example.com", kind: "quote_sent", related: quote, quote_id: quote.id)
#
# which records an EmailMessage (so the related record can show what happened), then
# delivers in the background with retries. Each message:
# - comes from the platform address as "<Business> via Shadetree", with the business's
#   email as reply-to, so replies reach the owner;
# - uses the branded layout (logo, color, contact footer) with a plain-text part; the logo
#   travels inside the email (see #attach_logo);
# - isn't sent to an address the business has suppressed (the mail server refused it);
# - is held, not sent, while Shadetree checks a business renamed after it had sent documents
#   (#580, Business#send_review_pending?); an operator releases or suspends. #673: a new
#   account's email over the day's limit is held until the next day (NewAccountLimits).
class ClientMailer < ApplicationMailer
  layout "mailer_client"
  helper FormattingHelper
  helper ClientEmailHelper
  self.delivery_job = ClientMailDeliveryJob

  around_action :within_business
  after_deliver :record_sent

  def self.send_later(action, business:, to:, kind:, related: nil, **params)
    EmailCatalog.find(kind)
    # #580: held for Shadetree's quick check (after a rename); #673: or, for a new account, until
    # tomorrow once today's limit is used (NewAccountLimits). Never the owner's test email.
    business.check_wording!("an email", params[:subject], params[:message]) unless kind.to_s == "test_message" # #673
    if kind.to_s != "test_message" && (business.send_review_pending? || NewAccountLimits.reached?(business))
      hold_reason = ("daily_limit" unless business.send_review_pending?)
      held = { "mailer" => name, "action" => action.to_s, "params" => ActiveJob::Arguments.serialize([ params ]) }
      return Tenancy.with_business(business) { EmailMessage.create!(kind:, to:, related:, status: "held", hold_reason:, held_delivery: held) }
    end

    message = Tenancy.with_business(business) { EmailMessage.create!(kind:, to:, related:) }
    with(**params, business_id: business.id, email_message_id: message.id).public_send(action).deliver_later
    message
  end

  # Sends the business owner a sample, so they can check their branding and reply-to.
  def test_message
    @recipient_name = params[:recipient_name]
    client_mail subject: "Test email from #{@business.name}"
  end

  private

  # PLT-30 (owner, 2026-12-21): the Send page shows the real email, as it would go now, before
  # anything is sent: the same template and layout, with what's typed. Builds the message only:
  # nothing is recorded, attached or delivered, and the link and report addresses are stand-ins.
  def preview? = params[:preview].present?

  def preview_document(document)
    @details = document.details
    @sender = @details.business
    @branding = @sender.branding
    @contact = @details.contact
    @link = Struct.new(:token).new("preview") # a stand-in: the preview has no link (its links are removed)
    @logo_url = params[:logo_path]
    @note = params[:message].to_s
    mail(to: params[:to].presence || "client", subject: params[:subject].presence || self.class.default_subject(document))
  end

  # NTF-03: the business's own subject for this email, filled in, with its opening text in
  # @intro for the views; nil (and the default wording) when it hasn't customized the message.
  def custom_subject(kind, values)
    template = MessageTemplate.for_kind(kind) or return
    @intro = MessageTemplate.render(template.body, values)
    MessageTemplate.render_subject(template.subject, values)
  end

  def within_business(&)
    @business = Business.find(params[:business_id])
    Tenancy.with_business(@business) do
      @email_message = EmailMessage.find_by(id: params[:email_message_id])
      related = @email_message&.related
      # #581: an email about a sent quote or invoice (or a payment on one) shows the business as
      # the document was sent; anything else, as it is now.
      document = related.respond_to?(:sent_details) ? related : related.try(:invoice)
      @details = document&.details(live: false)
      @sender = @details&.business || @business
      @branding = @sender.branding
      @contact = @details&.contact || related.try(:contact) || @business # CAT-07: the document's location
      yield
    end
  end

  # The document changed after the email was queued (revised, voided, answered): what would go
  # out isn't what staff sent, so it's marked failed for them to send again.
  def skip_changed_document(subject:, error:)
    @email_message&.mark!("failed", subject:, error:)
    mail(to: @email_message&.to || params[:to], subject:, body: "").tap { _1.perform_deliveries = false }
  end

  def client_mail(subject:, to: @email_message&.to || params[:to], **options)
    if EmailSuppression.suppressed?(to)
      @email_message&.mark!("suppressed", subject:)
      return mail(to:, subject:).tap { _1.perform_deliveries = false }
    end
    unless ActionMailer::Base.perform_deliveries # production without SMTP settings
      @email_message&.mark!("failed", subject:, error: "Email sending isn't set up yet.")
      return mail(to:, subject:)
    end

    headers["X-Shadetree-Email"] = @email_message&.uid
    @report_url = report_url(AbuseReport.token(business: @business, source: "email", document: @details&.document, email_message: @email_message)) # #580
    attach_logo
    mail(to:, subject:, from: email_address_with_name(self.class.sending_address, "#{@sender.name} via Shadetree"),
         reply_to: @contact.contact_email.presence, **options)
  end

  # The logo is an inline part the HTML points to by Content-ID, not a link back to the app:
  # mail clients show it without "load images", opening the email sends us nothing (no open
  # signal), it works where the app isn't publicly reachable (staging behind a login), and
  # old emails keep the logo they were sent with. If it can't be read, the layout falls back
  # to the wordmark rather than failing the email.
  def attach_logo
    return unless @branding.logo?

    image = @branding.logo(:email).processed.image
    attachments.inline["logo.png"] = { mime_type: image.content_type, content: image.download }
    @logo_url = attachments.inline["logo.png"].url
  rescue StandardError => e
    Rails.error.report(e, handled: true, context: { business_id: @business.id, logo: "email" })
  end

  def record_sent
    return unless @email_message && message.perform_deliveries

    # The Message-ID we set (ApplicationMailer), to match the message up in the provider's logs.
    provider_id = message.message_id.to_s.delete("<>").presence
    @email_message.mark!("sent", provider_message_id: provider_id, subject: message.subject, attempts: @email_message.attempts + 1, error: nil)
  end

  # The address part of MAIL_FROM (the platform sending domain, ADR 0017).
  def self.sending_address = Mail::Address.new(default[:from]).address
end
