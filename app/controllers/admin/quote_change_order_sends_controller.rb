# QTE-10: a change order goes to the client like a quote (QTE-04): by email, with a button to the
# quote's page where they approve or decline it, or as the quote's link to send from the owner's
# own phone. Sending marks it sent (its validity starts then); a change order never counts toward
# the plan's quotes (owner, 2026-11-22). Office access only.
class Admin::QuoteChangeOrderSendsController < Admin::BaseController
  # OPS-03: what support may do while viewing as a member
  impersonation :allowed
  include ConfirmedSender

  requires_permission :office
  rate_limit to: EmailMessage::CLIENT_EMAILS_PER_HOUR, within: 1.hour, by: -> { current_business.id }, only: :create, scope: "client-emails",
             with: -> { redirect_to admin_quote_path(params[:quote_id]), alert: "That's a lot of emails in an hour. Try again later." }

  before_action :set_change_order
  before_action :require_sendable
  before_action :require_confirmed_sender, only: :create
  before_action -> { require_reachable_business(@quote, new_admin_quote_change_order_send_path(@quote, @order)) }, only: :create # #519

  def new
    @form = QuoteSendForm.new(to: @quote.client.primary_email&.value, subject: default_subject, message: default_message)
    @link = @quote.client_link! if @order.sent? && current_user.can_send_to_clients? && !links_held? # #580
  end

  def create
    return refuse_links_during_review(new_admin_quote_change_order_send_path(@quote, @order)) if params[:channel] == "link" && links_held? # #580

    params[:channel] == "link" ? send_link : send_email
  rescue QuoteChangeOrder::Refused => error
    redirect_to edit_or_show_path, alert: error.message
  end

  private

  def set_change_order
    @quote = Quote.includes(:client).find_by_param!(params[:quote_id])
    @order = @quote.change_orders.find_by_param!(params[:change_order_id])
  end

  # Only a draft (or one already sent and still valid) that adds or raises something, with nothing
  # in the way.
  def require_sendable
    problem = if !(@order.draft? || @order.open_for_response?) then "#{@order.label} is #{@order.status_label.downcase}, so it can't be sent."
    elsif @quote.client.erased? then "This client's details were erased, so nothing more can be sent to them."
    elsif (found = @order.problems).any? then found.first
    elsif !@order.needs_approval? then "#{@order.label} only lowers the quote, so it applies straight away: use Apply."
    end
    redirect_to edit_or_show_path, alert: problem if problem
  end

  def edit_or_show_path = @order.draft? ? edit_admin_quote_change_order_path(@quote, @order) : admin_quote_change_order_path(@quote, @order)

  def send_link
    @order.mark_sent!(by: current_user, channel: "link")
    redirect_to new_admin_quote_change_order_send_path(@quote, @order), notice: "#{@order.label} is marked as sent. Copy the link and send it from your phone."
  end

  def send_email
    @form = QuoteSendForm.new(params.expect(quote_send: %i[to cc subject message]))
    return render(:new, status: :unprocessable_content) unless @form.valid?

    email = QuoteChangeOrder.transaction do
      link = @order.mark_sent!(by: current_user, channel: "email")
      QuoteMailer.send_later(:change_order, business: current_business, to: @form.to, kind: "quote_change_order", related: @quote,
                                            quote_id: @quote.id, change_order_id: @order.id, link_id: link.id, subject: @form.subject, message: @form.message, cc: @form.cc_header)
    end
    redirect_to admin_quote_path(@quote), notice: email_sent_notice(email, @order.label, @form.to)
  end

  def default_subject = QuoteMailer.change_order_subject(@quote, @order)

  def default_message
    name = @quote.client.display_name.split.first
    "Hi #{name},\n\nThe work on quote #{@quote.number} has changed. You can see what's different, and approve or decline it, with the button below. " \
      "Nothing changes until you approve.\n\nAny questions, just reply to this email.\n\n#{current_user.first_name.presence || current_business.name}"
  end
end
