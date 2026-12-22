# PAY-09: a refund staff gave on a payment they recorded, with what it was for; changing that; and
# cancelling one that never happened. The provider's refunds on card payments arrive by themselves
# and are decided here too (decide). The history keeps all of it.
class Admin::InvoiceRefundsController < Admin::BaseController
  # OPS-03: what support may do while viewing as a member
  impersonation :allowed
  requires_permission :office

  before_action :set_invoice
  before_action :set_payment, only: %i[new create]
  before_action :set_refund, only: %i[decide edit update destroy]
  rescue_from ActiveRecord::StaleObjectError, with: :changed_meanwhile

  def new
    @refund = @invoice.refunds.new(payment: @payment, currency: @invoice.currency, refunded_on: current_business.today)
    @refund.amount = Money.new(@payment.refundable_cents, @payment.currency)
  end

  def create
    return redirect_to(admin_invoice_path(@invoice), notice: "That refund is already recorded.") if entry && Refund.exists?(uid: entry)

    @refund = @invoice.record_refund!(@payment, by: current_user, kind: params[:kind], due_on: params[:due_on], uid: entry, **refund_params)
    return render(:new, status: :unprocessable_content) if @refund.errors.any?

    redirect_to admin_invoice_path(@invoice), notice: "#{helpers.money(@refund.amount)} refund recorded. #{due_notice}"
  rescue ActiveRecord::RecordNotUnique
    redirect_to admin_invoice_path(@invoice), notice: "That refund is already recorded."
  rescue InvoiceRefunds::Refused => error
    redirect_to admin_invoice_path(@invoice), alert: error.message
  end

  # The review card's buttons: one press each.
  def decide
    @invoice.decide_refund!(@refund, kind: params[:kind], by: current_user, amount_cents: decided_cents, note: params[:note], due_on: params[:due_on])
    redirect_to admin_invoice_path(@invoice), notice: "Saved: #{RefundDecision::KINDS.fetch(params[:kind]).downcase_first}. #{due_notice}"
  rescue InvoiceRefunds::Refused => error
    redirect_to admin_invoice_path(@invoice, anchor: "refund-review"), alert: error.message
  end

  def edit; end

  # Another decision for the same money.
  def update
    decision = @refund.decisions.find_by!(uid: params[:decision])
    @invoice.change_refund_decision!(decision, kind: params[:kind], reason: params[:reason], by: current_user, due_on: params[:due_on])
    redirect_to admin_invoice_path(@invoice), notice: "Saved: #{RefundDecision::KINDS.fetch(params[:kind]).downcase_first}. #{due_notice}"
  rescue InvoiceRefunds::Refused => error
    @change_error = error.message
    @refund.reload
    render :edit, status: :unprocessable_content
  end

  def destroy
    @invoice.cancel_refund!(@refund, reason: params[:reason], by: current_user)
    redirect_to admin_invoice_path(@invoice), notice: "Refund cancelled. #{due_notice}"
  rescue InvoiceRefunds::Refused => error
    @cancel_error = error.message
    @refund.reload
    render :edit, status: :unprocessable_content
  end

  private

  def set_invoice = @invoice = Invoice.find_by_param!(params[:invoice_id])

  def set_payment
    @payment = @invoice.payments.find_by_param!(params[:payment_id])
    if @payment.online? then redirect_to admin_invoice_path(@invoice), alert: "Card refunds come from your payment provider: refund it there, and it shows here."
    elsif @invoice.void? then redirect_to admin_invoice_path(@invoice), alert: "Invoice #{@invoice.number} is void."
    elsif @invoice.draft? then redirect_to helpers.staff_invoice_path(@invoice), alert: "Send or discard the changes to invoice #{@invoice.number} first."
    elsif !@payment.refundable_cents.positive? then redirect_to admin_invoice_path(@invoice), alert: "All of that payment has been refunded."
    end
  end

  def set_refund = @refund = @invoice.refunds.find_by_param!(params[:id])
  def refund_params = params.expect(refund: %i[amount refunded_on reason]).to_h.symbolize_keys

  # The form's own id, so sending it twice records one refund.
  def entry = params[:entry].to_s[/\A[1-9A-HJ-NP-Za-km-z]{#{BusinessOwned::UID_LENGTH}}\z/]

  # What's typed in the review card's amount: dollars and cents; left as it was, all of it.
  def decided_cents
    text = params[:amount].to_s.strip
    return if text.empty?
    raise InvoiceRefunds::Refused, "Type the amount in dollars and cents, like 50.00." unless text.match?(BillingCredits::AMOUNT)

    (text.delete("$,").to_d * 100).round.to_i
  end

  def due_notice
    @invoice.reload
    return "#{helpers.money(@invoice.refund_review)} still needs your review." if @invoice.refund_review?

    over = @invoice.amount_paid_cents + @invoice.refund_credit_cents - @invoice.total_cents
    return "#{@invoice.client.display_name} has now paid #{helpers.money(Money.new(over, @invoice.currency))} too much." if over.positive?

    @invoice.balance.positive? ? "#{helpers.money(@invoice.balance)} is due by #{helpers.l(@invoice.due_on)}." : "Nothing is due on invoice #{@invoice.number}."
  end

  def changed_meanwhile = redirect_to(admin_invoice_path(@invoice), alert: "Someone else just changed this invoice. Check it and try again.")
end
