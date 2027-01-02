# Sending an invoice (PAY-02), as quotes are sent (QTE-04): by email (the branded email with a
# "View invoice" button and the PDF attached), or by getting the link to send from the owner's
# own phone. The first send of a draft or a revision marks the invoice sent; resends of an
# unpaid invoice are recorded the same way.
class Admin::InvoiceSendsController < Admin::BaseController
  # OPS-03: what support may do while viewing as a member
  impersonation :allowed
  include ConfirmedSender
  include ZeroTotalGuard
  include ClientAllowance
  include TestSendGuard
  include EmailPreviewing
  include SendingByText # NTF-09

  requires_permission :office
  # Emails per business per hour (shared with quotes' limit), and per invoice per day.
  rate_limit to: EmailMessage::CLIENT_EMAILS_PER_HOUR, within: 1.hour, by: -> { current_business.id }, only: :create, scope: "client-emails",
             with: -> { redirect_to new_admin_invoice_send_path(params[:invoice_id]), alert: "That's a lot of emails in an hour. Try again later." }
  EMAILS_PER_INVOICE_PER_DAY = 5

  before_action :set_invoice
  before_action :require_sendable
  before_action :require_named_lines
  before_action :require_confirmed_sender, only: :create
  before_action -> { refuse_test_send_elsewhere(@invoice, :invoice_send, new_admin_invoice_send_path(@invoice, from: ("setup" if from_setup?))) }, only: :create # #618
  before_action -> { require_reachable_business(@invoice, new_admin_invoice_send_path(@invoice)) }, only: :create # #519
  before_action :require_client_allowance, only: :create # #615
  zero_total_guard :@invoice, path: :new_admin_invoice_send_path

  def new
    subject, message = usual_wording
    @form = QuoteSendForm.new(to: @invoice.client.invoice_email&.value, subject:, message:)
    @template_choices = template_choices
    @text = new_text_form if by_text?
    # The link itself is client-facing: only for accounts that may send (ACC-01), and only once
    # there's something for the client to see.
    @link = @invoice.active_client_link if @invoice.client_visible? && current_user.can_send_to_clients? && !links_held? # #580
  end

  def create
    # #580: while Shadetree checks a renamed business, a link can't be handed out; email is held instead.
    return refuse_links_during_review(new_admin_invoice_send_path(@invoice)) if params[:channel].in?(%w[link text]) && links_held?

    case params[:channel]
    when "link" then send_link
    when "text" then send_text
    else send_email
    end
  rescue ClientAllowance::LimitReached
    refuse_new_client(new_admin_invoice_send_path(@invoice))
  rescue ActiveRecord::RecordInvalid => error
    problems = error.record.errors.full_messages.to_sentence
    redirect_to helpers.staff_invoice_path(@invoice.reload), alert: "Fix the invoice before sending: #{problems}."
  rescue ArgumentError => error # paid or voided since the page loaded
    redirect_to helpers.staff_invoice_path(@invoice.reload), alert: error.message
  end

  private

  def mailer_for_preview = InvoiceMailer
  def preview_params = { invoice_id: @invoice.id }
  def preview_document = @invoice

  def set_invoice = @invoice = Invoice.includes(:client, :line_items).find_by_param!(params[:invoice_id])

  def require_sendable
    return if @invoice.sendable?

    message = if @invoice.client.erased? then "This client's details were erased, so nothing more can be sent to them."
    elsif @invoice.line_items.empty? then "Add at least one line before sending."
    else "Invoice #{@invoice.number} is #{@invoice.status_label.downcase}, so it isn't sent again."
    end
    redirect_to(@invoice.editable? ? edit_admin_invoice_path(@invoice) : admin_invoice_path(@invoice), alert: message)
  end

  # #493: a draft's lines all have names before it goes out (a client would see a nameless row).
  def require_named_lines
    problem = @invoice.editable? && @invoice.unnamed_lines_problem or return
    redirect_to edit_admin_invoice_path(@invoice), alert: problem, flash: { line_names: true } # #590: an autosave with every line named clears it
  end

  # #615: an invoice's first send serves its client; at the plan's limit, one for a client not yet
  # served this period waits. Resends and revisions don't count again; payments are never blocked.
  def first_send? = @invoice.sent_at.nil?

  def require_client_allowance
    refuse_new_client(new_admin_invoice_send_path(@invoice)) if first_send? && !client_allowed?(@invoice)
  end

  def send_link
    record_link_send(channel: "link")
    redirect_to new_admin_invoice_send_path(@invoice), notice: "Invoice #{@invoice.number} is marked as sent. Copy the link and send it from your phone."
  end

  # Marks it sent and returns the client's link, for staff to send themselves.
  def record_link_send(channel:, recipient: nil)
    Invoice.transaction do
      claim_client_allowance!(@invoice) if first_send?
      @invoice.mark_sent!(by: current_user, channel:, recipient:)
      @invoice.client_link!
    end
  end

  def text_document = @invoice
  def send_page(**) = new_admin_invoice_send_path(@invoice, **)
  def only_numbers_on_file? = false

  def default_text
    about = " for #{@invoice.title}" if @invoice.title
    "#{text_greeting} Here's your #{"updated " if @invoice.revising?}invoice#{about}:"
  end

  def send_email
    @form = QuoteSendForm.new(params.expect(invoice_send: %i[to cc subject message]))
    valid = @form.valid? # (clears errors, so the daily limit is added after)
    @form.errors.add(:base, "This invoice has been emailed #{EMAILS_PER_INVOICE_PER_DAY} times today. Try again tomorrow.") if too_many_today?
    @template_choices = template_choices unless valid && @form.errors.empty?
    return render(:new, status: :unprocessable_content) unless valid && @form.errors.empty?

    # One transaction: the send and the email record commit together, and the email job is
    # enqueued only after commit, so an invoice is never "sent" without its email.
    Invoice.transaction do
      claim_client_allowance!(@invoice) if first_send?
      invoice_send = @invoice.mark_sent!(by: current_user, channel: "email", recipient: @form.to, cc: @form.cc_header)
      link = @invoice.client_link!
      email = InvoiceMailer.send_later(:sent, business: current_business, to: @form.to, kind: "invoice_sent", related: @invoice,
                                              invoice_id: @invoice.id, revision: @invoice.revision, link_id: link.id, subject: @form.subject, message: @form.message, cc: @form.cc_header)
      invoice_send.update!(email_message: email)
      @email = email
    end
    notice = email_sent_notice(@email, "Invoice #{@invoice.number}", @form.to)
    redirect_after_setup_step admin_invoice_path(@invoice), notice: # #618: from the checklist, back Home
  end

  def too_many_today? = @invoice.sends.unscope(:order).where(channel: "email", created_at: 1.day.ago..).count >= EMAILS_PER_INVOICE_PER_DAY

  # NTF-03: the usual wording, then the business's own templates, filled in for this invoice.
  def template_choices
    custom = MessageTemplate.custom.to_a
    return [] if custom.empty?

    values = MessageTemplate::Values.invoice(@invoice).merge(MessageTemplate::Values.sender(current_user, current_business))
    [ [ "Your usual wording", *usual_wording ] ] +
      custom.map { [ _1.name, MessageTemplate.render_subject(_1.subject, values), MessageTemplate.with_note(@invoice.message, MessageTemplate.render(_1.body, values)) ] }
  end

  # NTF-03: the business's own wording for this email if it has some, else the standard; the
  # document's own message to the client above either (#488).
  def usual_wording
    subject, message = templated_wording
    [ subject || InvoiceMailer.default_subject(@invoice), MessageTemplate.with_note(@invoice.message, message || default_message) ]
  end

  def templated_wording
    return if @invoice.revising? # a revised invoice says it's an updated version (the standard note)

    template = MessageTemplate.for_kind("invoice_sent") or return
    values = MessageTemplate::Values.invoice(@invoice).merge(MessageTemplate::Values.sender(current_user, current_business))
    [ MessageTemplate.render_subject(template.subject, values), MessageTemplate.render(template.body, values) ]
  end

  def default_message
    name = @invoice.client.display_name.split.first
    return "Hi #{name},\n\nHere's an updated version of invoice #{@invoice.number}. You can see the details with the button below, " \
           "and the PDF is attached.\n\nAny questions, just reply to this email.\n\n#{current_user.first_name.presence || current_business.name}" if @invoice.revising?

    "Hi #{name},\n\nThanks for your business. Your invoice is ready: you can see the details with the button below, " \
      "and the PDF is attached.\n\nAny questions, just reply to this email.\n\n#{current_user.first_name.presence || current_business.name}"
  end
end
