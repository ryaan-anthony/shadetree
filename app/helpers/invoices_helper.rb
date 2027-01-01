# PAY-01: how invoices read for staff.
module InvoicesHelper
  # The where-to for an invoice: the builder while it's a draft, else its page.
  def staff_invoice_path(invoice) = invoice.editable? ? edit_admin_invoice_path(invoice) : admin_invoice_path(invoice)

  # PAY-07: for the progress dialog, whenever deposits are paid and not yet applied: deposits only
  # come off work invoices, so progress billing beyond what's still expected less those deposits
  # leaves some of the deposit with nothing to come off (a hint, never a block).
  def deposit_cover_note(deposits)
    left = deposits.summary.left
    return unless left.positive?

    most = Money.new([ deposits.still_expected_cents - left, 0 ].max, deposits.quote.currency)
    "Deposits paid: #{money(Money.new(left, deposits.quote.currency))}. Bill at most #{money(most)} (what's still expected, minus deposits not yet taken off an invoice) or the rest of the deposit will be refunded."
  end

  # Its status (PLT-17's map), and Overdue beside it once the due date has passed (overdue isn't
  # a status). A sent invoice being revised says Revising, in its status's tone.
  def invoice_status_badge(invoice)
    safe_join([ status_badge(:invoice, invoice.status, invoice.status_label),
                (status_badge(:invoice, invoice.refund_state) if invoice.refund_state && !invoice.void?), # PAY-09
                (status_badge(:invoice, "refund_review") if invoice.refund_review?),
                (status_badge(:invoice, "overdue") if invoice.overdue?(current_business.today)) ].compact, " ")
  end

  # PAY-09: when a refund makes money due again, the date offered: the business's usual days from today.
  def default_refund_due_on = current_business.today + [ current_business.invoice_due_days.to_i, 7 ].max

  EVENT_LABELS = { "created" => "Created", "sent" => "Sent", "revised" => "Revised", "revision_discarded" => "Changes discarded", "partially_paid" => "Partly paid",
                   "paid" => "Paid", "voided" => "Voided", "reopened" => "Awaiting payment again",
                   "payment_recorded" => "Payment recorded", "payment_changed" => "Payment changed", "payment_deleted" => "Payment deleted", "repriced" => "Re-priced",
                   "payment_received" => "Paid online", "payment_refunded" => "Refund in Stripe", "payment_disputed" => "Dispute in Stripe",
                   "progress_refitted" => "Fitted to what's left", "deposit_released" => "Stopped asking for the rest",
                   "refund_recorded" => "Refund recorded", "refund_decided" => "Refund reviewed", "refund_failed" => "Refund didn't go through",
                   "text_opened" => "Late reminder opened as a text", "text_skipped" => "Late reminder skipped" }.freeze

  # "$50.00, check (1042), received Nov 18, 2026", from Payment#summary.
  def payment_summary_text(summary, raw: false)
    method = Payment.method_in_sentence(summary["method"]) || summary["method"]
    method = summary["detail"] if summary["detail"] # PAY-04: "Visa ending 4242"
    # A recorded payment's reference (a check number) is the business's own; an online one's is
    # Stripe's, shown only in the invoice's Payments card (PLT-18).
    reference = raw ? summary["reference"].presence : Payment.bare_reference(summary["method"], summary["reference"]) # PLT-25: "check (#1042)", the method once
    method = "#{method} (#{reference})" if reference && summary["method"].in?(Payment::RECORDED_METHODS)
    "#{money(Money.new(summary["amount_cents"].to_i, summary["currency"]))}, #{method}, received #{l(Date.iso8601(summary["received_on"]))}"
  end

  # "before → after". PLT-25: a reference edited only by the method's name ("Check #1042" to
  # "#1042") shows as typed, so the change isn't read as none.
  def payment_change_text(before, after)
    texts = [ before, after ].map { payment_summary_text(_1) }
    texts = [ before, after ].map { payment_summary_text(_1, raw: true) } if texts.uniq.one? && before["reference"] != after["reference"]
    texts.join(" → ")
  end

  # One line of its history: "Created from job J-0004 by Maria".
  def invoice_event_text(event)
    from = " from #{event.data["from"]} #{event.data["number"]}" if event.kind == "created" && event.data["from"]
    reason = ": “#{event.data["reason"]}”" if event.data["reason"].present?
    by = " by #{event.actor_label}" if event.user
    how = { "email" => " by email", "link" => " as a link", "text" => " as a text", "payment" => " (paid on the spot)" }[event.data["channel"]] if event.kind == "sent"
    how = ": #{payment_summary_text(event.data["after"] || event.data)}" if event.kind.start_with?("payment_")
    how = ": #{payment_change_text(event.data["before"], event.data["after"])}" if event.kind == "payment_changed"
    how = ": #{money(Money.new(event.data["refunded_cents"].to_i, event.data["currency"]))} of #{payment_summary_text(event.data)}" if event.kind == "payment_refunded"
    how = ": #{Payment::DISPUTE_STATUSES.fetch(event.data["dispute"].to_s, "updated").downcase}, #{payment_summary_text(event.data)}" if event.kind == "payment_disputed"
    revision = " (revision #{event.data["revision"]})" if event.kind == "sent" && event.data["revision"].to_i > 1
    how = " for #{event.data["location"]} (#{Array(event.data["changed"]).join(" and ")})" if event.kind == "repriced"
    how = refit_text(event.data) if event.kind == "progress_refitted"
    how = " (#{money(Money.new(event.data["amount_cents"].to_i, event.data["currency"] || event.invoice.currency))})" if event.kind == "deposit_released" # PAY-07
    return "Nothing left to bill on #{Array(event.data["zeroed"]).to_sentence}#{by}" if event.kind == "progress_refitted" && Array(event.data["zeroed"]).any? && Array(event.data["lowered"]).empty? && Array(event.data["removed"]).empty?
    label = event.kind == "sent" && event.data["channel"] == "payment" ? "Marked sent" : EVENT_LABELS.fetch(event.kind)
    # PAY-07: a void after a refund: what came off the void invoice and was refunded isn't asked again.
    label = "No longer asked for, refunded after it came off an invoice since voided" if event.kind == "deposit_released" && event.data["after_void"]
    if event.kind.start_with?("refund_") # PAY-09
      amount = money(Money.new(event.data["amount_cents"].to_i, event.data["currency"] || event.invoice.currency))
      how = ": #{amount}"
      how += ", #{RefundDecision::KINDS.fetch(event.data["decision"]).downcase_first}" if event.kind == "refund_decided"
      how += ", due #{l(Date.iso8601(event.data["due_on"]))}" if event.data["due_on"]
      label = "Refund changed" if event.data["was"]
      label = "Refund cancelled" if event.kind == "refund_failed" && event.user
    end
    label = "Nothing due: marked paid" if event.kind == "paid" && event.data["nothing_due"] # PAY-08
    "#{label}#{how}#{revision}#{from}#{by}#{reason}"
  end

  # PAY-08 (B18): ": Roof lowered to what's left; Gutters taken off, nothing left to bill".
  def refit_text(data)
    parts = [ ("#{Array(data["lowered"]).to_sentence} lowered to what's left" if Array(data["lowered"]).any?),
              ("#{Array(data["removed"]).to_sentence} taken off, nothing left to bill" if Array(data["removed"]).any?),
              ("nothing left to bill on #{Array(data["zeroed"]).to_sentence}" if Array(data["zeroed"]).any?) ].compact
    ": #{parts.join("; ")}"
  end
end
