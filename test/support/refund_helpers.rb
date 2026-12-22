# PAY-09: refunds a payment provider reports, without one. `report_refunds!` makes the provider's list
# come to `cents` in all: a new refund for more, or the newest failing (and what's left of it made
# again) for less.
module RefundHelpers
  def provider_list(payment)
    Refund.where(payment_id: payment.id, source: "online").order(:id).map do |refund|
      { "id" => refund.provider_refund_id, "amount" => refund.amount_cents, "status" => (refund.failed? ? "failed" : "succeeded"), "created" => refund.created_at.to_i }
    end
  end

  def provider_refund(cents, status: "succeeded", id: "re_#{SecureRandom.hex(6)}", created: Time.current) = { "id" => id, "amount" => cents, "status" => status, "created" => created.to_i }

  def report_refunds!(invoice, payment, cents)
    list = provider_list(payment)
    live = -> { list.reject { _1["status"] == "failed" } }
    live.call.last["status"] = "failed" while live.call.sum { _1["amount"] } > cents
    more = cents - live.call.sum { _1["amount"] }
    list << provider_refund(more) if more.positive?
    invoice.reload.sync_refunds!(payment.reload, list)
  end

  def fail_refund!(refund)
    list = provider_list(refund.payment).each { _1["status"] = "failed" if _1["id"] == refund.provider_refund_id }
    refund.invoice.sync_refunds!(refund.payment, list)
  end
end
