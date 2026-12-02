# QTE-10: Change quote. An approved quote that isn't closed opens the builder on a proposed change
# (the waiting draft if there is one); it autosaves like the quote builder. A change that adds or
# raises anything is sent to the client (QuoteChangeOrderSendsController); one that only lowers
# the quote is applied here, and the client is emailed "Your quote was updated". Office access
# only; another business's quotes and change orders aren't found. Also "Quote the rest": a new
# draft for what completed jobs did short.
class Admin::QuoteChangeOrdersController < Admin::BaseController
  # OPS-03: what support may do while viewing as a member
  impersonation :allowed
  include ConfirmedSender
  include DocumentBuilder

  requires_permission :office
  before_action :set_quote
  before_action :set_change_order, except: %i[create quote_the_rest]
  before_action :require_draft, only: %i[edit update]
  # The reduction emails the client.
  before_action :require_confirmed_sender, only: :apply, if: -> { @quote.client.primary_email }

  def create
    order = QuoteChangeOrder.start!(@quote, by: current_user)
    redirect_to edit_admin_quote_change_order_path(@quote, order)
  rescue QuoteChangeOrder::Refused => error
    redirect_to admin_quote_path(@quote), alert: error.message
  end

  def show; end

  def edit; end

  # The builder's autosave: the whole change, with the lock_version it was rendered from.
  def update
    attrs = params.require(:change_order).permit(:lock_version, :lines_present, :message, :discount_kind, :discount_value,
                                                 lines: [ %i[key catalog_item name description quantity unit unit_price taxable discount_kind discount_value] ])
    saved = QuoteChangeOrder.transaction do
      @order.updated_at = Time.current
      @order.lock_version = attrs[:lock_version] if attrs.key?(:lock_version)
      @order.message = attrs[:message] if attrs.key?(:message)
      @order.set_discount(attrs[:discount_kind], attrs[:discount_value]) if attrs.key?(:discount_kind)
      @order.assign_rows((attrs[:lines] || {}).values) if attrs.key?(:lines) || attrs[:lines_present]
      @order.save || raise(ActiveRecord::Rollback)
    end
    @saved = saved
    response.set_header("X-Lock-Version", @order.lock_version.to_s)
    respond_to do |format|
      format.turbo_stream { render :update, status: (saved ? :ok : :unprocessable_content) }
      format.html { saved ? redirect_to(edit_admin_quote_change_order_path(@quote, @order), notice: "#{@order.label} saved.") : render(:edit, status: :unprocessable_content) }
    end
  rescue ActiveRecord::StaleObjectError
    respond_to do |format|
      format.turbo_stream { render :stale, status: :conflict }
      format.html { redirect_to edit_admin_quote_change_order_path(@quote, @order), alert: "This change was saved in another tab or by someone else. Here's the latest version." }
    end
  end

  # A draft is deleted (nothing was sent).
  def destroy
    return redirect_to(admin_quote_change_order_path(@quote, @order), alert: "Only a draft can be deleted.") unless @order.draft?

    @order.destroy!
    redirect_to admin_quote_path(@quote), notice: "#{@order.label} deleted. Quote #{@quote.number} is as it was."
  end

  # A reduction applies at once, and the client is told with the old and new total.
  def apply
    if params[:lock_version].present? && params[:lock_version].to_s != @order.lock_version.to_s
      return redirect_to(edit_admin_quote_change_order_path(@quote, @order), alert: "This change was saved in another tab or by someone else. Check it, then apply it again.")
    end

    @order.apply_reduction!(by: current_user)
    emailed = @order.reload && updated_email
    redirect_to admin_quote_path(@quote), notice: "Quote #{@quote.number} updated. #{emailed ? "#{@quote.client.display_name} was emailed the new total." : "#{@quote.client.display_name} has no email on file: let them know."}"
  rescue QuoteChangeOrder::Refused => error
    redirect_to edit_admin_quote_change_order_path(@quote, @order), alert: error.message
  end

  # A change the client agreed to by phone, recorded with who approved and a note, when the business
  # allows it (Settings, "Staff can mark a change approved for the client"; owner, 2026-12-02).
  def approve
    unless current_business.staff_approve_change_orders
      return redirect_to(admin_quote_change_order_path(@quote, @order), alert: "Turn on \"Staff can mark a change approved for the client\" in Settings first.")
    end

    attrs = params.expect(quote_response: %i[signer_name message]).to_h.symbolize_keys
    @order.record_response!(:approve, by: current_user, version: params[:version].presence || -1, **attrs) # a form without one is old
    redirect_to admin_quote_path(@quote), notice: "#{@order.label} marked approved. Quote #{@quote.number} is updated."
  rescue ActiveRecord::RecordInvalid => error
    @approval_form = error.record
    render :show, status: :unprocessable_content
  rescue QuoteChangeOrder::NotOpen, QuoteChangeOrder::Changed, QuoteChangeOrder::Refused => error
    redirect_to admin_quote_change_order_path(@quote, @order), alert: error.message
  end

  def withdraw
    @order.withdraw!(by: current_user)
    redirect_to admin_quote_path(@quote), notice: "#{@order.label} withdrawn. The client's page no longer asks them to approve it."
  rescue QuoteChangeOrder::Refused => error
    redirect_to admin_quote_change_order_path(@quote, @order), alert: error.message
  end

  # "Quote the rest": a new draft with what completed jobs did short.
  def quote_the_rest
    copy = @quote.quote_the_rest!(by: current_user)
    redirect_to edit_admin_quote_path(copy), notice: "Draft #{copy.number}: the rest of #{@quote.number}. Check it, then send it."
  rescue Quote::WorkRefused => error
    redirect_to admin_quote_path(@quote), alert: error.message
  end

  private

  def set_quote = @quote = Quote.includes(:client).find_by_param!(params[:quote_id] || params[:id])
  def set_change_order = @order = @quote.change_orders.includes(line_items: :catalog_item).find_by_param!(params[:id])

  def require_draft
    redirect_to admin_quote_change_order_path(@quote, @order), alert: "#{@order.label} was sent, so it can't be changed. Withdraw it to start again." unless @order.draft?
  end

  # "Your quote was updated", once the reduction is saved; false when there's no address to send to.
  def updated_email
    to = @quote.client.primary_email&.value or return false
    return false if @quote.client.erased? || EmailMessage.hourly_limit_reached?

    link = @quote.client_link!
    QuoteMailer.send_later(:updated, business: current_business, to:, kind: "quote_updated", related: @quote, quote_id: @quote.id, change_order_id: @order.id, link_id: link.id)
    true
  end

  def builder_document = @order
end
