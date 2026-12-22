require "test_helper"

# PAY-09: refunds as their own entries, what a person decides each was for, and the one definition of
# what's due: total − credits for refunds owed back − (collected − refunded), with nothing asked for
# while one is under review.
class InvoiceRefundsTest < ActiveSupport::TestCase
  setup do
    @business = businesses(:one)
    @business.update!(plan_overrides: { "features" => { "automations" => true } })
    @owner = users(:one)
    @client = as_business(@business) { Client.create!(display_name: "Pat Lee", contact_methods_attributes: [ { kind: "phone", value: "5550100100" } ]) }
    @today = @business.today
  end

  def invoice(total = "1000", **attributes)
    as_business(@business) do
      invoice = Invoice.start(client: @client)
      invoice.sync_line_items([ { "key" => "a", "name" => "Roof", "quantity" => "1", "unit_price" => total, "taxable" => "0" } ])
      invoice.tax_rates = []
      invoice.save!
      invoice.mark_sent!(by: @owner, channel: "link")
      invoice.update_columns(attributes) if attributes.any?
      invoice
    end
  end

  def on(invoice, &) = as_business(@business) { invoice.reload.then(&) }
  def pay(invoice, amount) = on(invoice) { _1.record_payment!(by: @owner, amount:, received_on: @today, payment_method: "cash") }
  def pay_by_card(invoice, cents, intent: "pi_#{SecureRandom.hex(4)}") = on(invoice) { _1.record_online_payment!(intent_id: intent, amount_cents: cents, currency: "USD").first }
  def refund(invoice, payment, amount, kind, **more) = on(invoice) { _1.record_refund!(payment.reload, by: @owner, amount:, refunded_on: @today, reason: "Agreed", kind:, **more) }
  def reported(invoice, payment, cents) = as_business(@business) { report_refunds!(invoice, payment, cents) }
  def due(invoice) = on(invoice) { [ _1.status, _1.balance.cents ] }
  def review(invoice) = on(invoice) { _1.refund_review_cents }
  def the_refund(invoice) = as_business(@business) { invoice.refunds.reload.last }
  def decide(invoice, kind, **more) = on(invoice) { _1.decide_refund!(the_refund(invoice), kind:, by: @owner, **more) }
  def change(invoice, kind, **more) = on(invoice) { _1.change_refund_decision!(the_refund(invoice).live_decisions.last, kind:, reason: "It was a mistake", by: @owner, **more) }

  test "the owner's check: $1,000 paid, refunded as owed back, reversed, paid again on the same invoice" do
    bill = invoice
    first = pay(bill, "1000")
    refund(bill, first, "1000", "owed_back")
    assert_equal [ "paid", 0 ], due(bill)
    change(bill, "still_owed", due_on: @today + 14)
    assert_equal [ "sent", 1000_00 ], due(bill)
    assert_equal [ @today + 14, nil ], on(bill) { [ _1.due_on, _1.paid_at ] }
    pay(bill, "1000")
    assert_equal [ "paid", 0 ], due(bill)
    on(bill) do |it|
      assert_equal [ 1000_00, 1000_00, 2000_00 ], [ it.amount_paid_cents, it.amount_refunded_cents, it.amount_collected.cents ]
      assert_equal %w[paid reopened paid], it.events.map(&:kind).select { _1.in?(%w[paid reopened]) }, "each step stays in its history"
      assert_equal 1000_00, first.reload.amount_cents, "the first payment is never edited"
      refused = assert_raises(InvoiceRefunds::Refused) { it.change_refund_decision!(the_refund(bill).live_decisions.last, kind: "owed_back", reason: "x", by: @owner) }
      assert_match "They've paid since", refused.message
    end
  end

  test "the owner's check: the refund failed and the money came back; and a payment that bounced with no refund" do
    bill = invoice
    card = pay_by_card(bill, 1000_00)
    reported(bill, card, 1000_00)
    decide(bill, "owed_back")
    assert_equal [ "paid", 0 ], due(bill)
    assert_equal [ :failed ], as_business(@business) { fail_refund!(the_refund(bill)) }
    assert_equal [ "paid", 0 ], due(bill)
    assert_equal [ 1000_00, 0, 0 ], on(bill) { [ _1.amount_paid_cents, _1.amount_refunded_cents, _1.refund_credit_cents ] }
    assert as_business(@business) { the_refund(bill).then { |refund| refund.failed? && refund.live_decisions.empty? } }
    assert_empty as_business(@business) { fail_refund!(the_refund(bill)) }, "told twice, applied once"

    bounced = invoice
    check = pay(bounced, "1000")
    on(bounced) { _1.delete_payment!(check, by: @owner, reason: "Check bounced") }
    assert_equal [ "sent", 1000_00 ], due(bounced)
  end

  test "a reported refund is due from nobody till it's decided; each decision, and splitting one" do
    bill = invoice
    card = pay_by_card(bill, 1000_00)
    reported(bill, card, 300_00)
    assert_equal [ [ "paid", 0 ], 300_00 ], [ due(bill), review(bill) ]
    reported(bill, card, 300_00)
    assert_equal 1, as_business(@business) { bill.refunds.count }, "a repeat changes nothing"

    decide(bill, "owed_back", amount_cents: 100_00)
    assert_equal [ [ "paid", 0 ], 200_00 ], [ due(bill), review(bill) ]
    decide(bill, "still_owed", amount_cents: 150_00, due_on: @today + 7)
    assert_equal [ [ "partially_paid", 150_00 ], 50_00 ], [ due(bill), review(bill) ]
    decide(bill, "dispute")
    assert_equal [ [ "partially_paid", 200_00 ], 0 ], [ due(bill), review(bill) ]
    assert_equal "That refund has already been decided.", assert_raises(InvoiceRefunds::Refused) { decide(bill, "owed_back") }.message
  end

  test "nothing's decided without a person: not even when the quote owes exactly that" do
    bill = invoice
    card = pay_by_card(bill, 1000_00)
    reported(bill, card, 20_00)
    assert_equal [ 0, 20_00 ], on(bill) { [ _1.refund_credit_cents, _1.refund_review_cents ] }
    assert_empty as_business(@business) { RefundDecision.all.to_a }
  end

  test "a decision is only for what's left to decide, needs a real new date, and a reason to change" do
    bill = invoice
    card = pay_by_card(bill, 1000_00)
    reported(bill, card, 100_00)
    said = ->(kind = "owed_back", **more) { assert_raises(InvoiceRefunds::Refused) { decide(bill, kind, **more) }.message }
    assert_equal "Decide from $0.01 to $100.00 of it.", said.(amount_cents: 100_01)
    assert_equal "Decide from $0.01 to $100.00 of it.", said.(amount_cents: 0)
    assert_equal "Say what the refund was for.", said.("gift")
    assert_equal "The new due date is missing.", said.("still_owed")
    assert_equal "The new due date can't be in the past.", said.("still_owed", due_on: @today - 1)
    decide(bill, "owed_back")
    assert_equal "Say why it's changing.", assert_raises(InvoiceRefunds::Refused) { on(bill) { _1.change_refund_decision!(the_refund(bill).live_decisions.last, kind: "dispute", reason: " ", by: @owner) } }.message
  end

  test "overdue, its totals and reminders leave out an invoice under review, and only that one" do
    bill, other = invoice(due_on: @today, issued_on: @today), invoice("80")
    rule = as_business(@business) { AutomationRule.create!(name: "Chase", trigger: "invoice_overdue", actions: [ { "type" => "notify_team", "team" => "office" } ]) }
    card = pay_by_card(bill, 600_00)
    late = ->(it) { it.update_columns(issued_on: @today - 20, due_on: @today - 3) }
    as_business(@business) { [ bill, other ].each(&late) }
    as_business(@business) { rule.update_columns(created_at: 30.days.ago) }
    chased = -> { as_business(@business) { Automation.overdue_without_run(rule, @business).pluck(:id) } }
    assert_equal [ bill.id, other.id ].sort, chased.call.sort

    reported(bill, card, 100_00)
    assert_equal [ other.id ], chased.call
    as_business(@business) do
      assert_not bill.reload.overdue?
      assert_equal [ 1, [ other.id ] ], [ Invoice.filter_counts(today: @today)["overdue"], Invoice.filtered("overdue", today: @today).pluck(:id) ]
      assert_equal [ [ Money.new(480_00, "USD") ], [ Money.new(80_00, "USD") ] ], Invoice.owed(today: @today).values_at(:outstanding, :overdue), "$400 of it was still due, $100 is under review"
    end
    decide(bill, "owed_back")
    assert_equal [ bill.id, other.id ].sort, chased.call.sort, "the $400 left is overdue again"
  end

  test "a reminder waiting while a refund is reviewed is skipped, and has its turn once it's decided" do
    bill = invoice(due_on: @today, issued_on: @today)
    rule = as_business(@business) { AutomationRule.create!(name: "Chase", trigger: "invoice_overdue", actions: [ { "type" => "notify_team", "team" => "office" } ]) }
    card = pay_by_card(bill, 600_00)
    as_business(@business) { bill.update_columns(issued_on: @today - 20, due_on: @today - 3) && rule.update_columns(created_at: 30.days.ago) }
    run = as_business(@business) { Automation.start(rule, bill.reload) }
    reported(bill, card, 100_00)
    as_business(@business) do
      Automation.perform(run.reload)
      assert_equal [ "skipped", Automation::UNDER_REVIEW ], [ run.reload.status, run.log.last["detail"] ]
    end
    decide(bill, "owed_back")
    as_business(@business) { assert_equal [ bill.id ], Automation.overdue_without_run(rule, @business).pluck(:id) }
  end

  test "money due again is reminded about again from its new date, though it was chased before; a dispute's isn't" do
    bill = invoice(due_on: @today, issued_on: @today)
    rule = as_business(@business) { AutomationRule.create!(name: "Chase", trigger: "invoice_overdue", actions: [ { "type" => "notify_team", "team" => "office" } ]) }
    as_business(@business) { rule.update_columns(created_at: 30.days.ago) && Automation.start(rule, bill) }
    card = pay_by_card(bill, 1000_00)
    reported(bill, card, 1000_00)
    decide(bill, "still_owed", due_on: @today + 5)
    chased = -> { as_business(@business) { Automation.overdue_without_run(rule, @business).pluck(:id) } }
    assert_empty chased.call
    as_business(@business) { bill.reload.update_columns(issued_on: @today - 9, due_on: @today - 1) }
    assert_equal [ bill.id ], chased.call
    change(bill, "dispute")
    assert_empty chased.call
  end

  test "a refund of an overpayment, or on a void invoice, leaves nothing to decide" do
    bill = invoice
    pay_by_card(bill, 1000_00)
    second = pay_by_card(bill, 1000_00)
    reported(bill, second, 1000_00)
    assert_equal [ [ "paid", 0 ], 0 ], [ due(bill), review(bill) ]
    pay_by_card(bill, 100_00).then { |third| reported(bill, third, 100_00) }
    assert_equal 0, review(bill)

    void = invoice("40")
    on(void) { _1.void!(reason: "Duplicate", by: @owner) }
    late = pay_by_card(void, 40_00)
    reported(void, late, 40_00)
    assert_equal [ "void", 0, 0 ], on(void) { [ _1.status, _1.refund_review_cents, _1.amount_paid_cents ] }
  end

  # Review of PAY-09: notices come late, twice and out of order; what counts is the provider's list.
  test "the provider's list: an old copy changes nothing, a failed one stays failed, only its own refund is undone" do
    bill = invoice
    card = pay_by_card(bill, 1000_00)
    sync = ->(*list) { on(bill) { _1.sync_refunds!(card.reload, list) } }
    first, second = provider_refund(100_00, id: "re_1"), provider_refund(100_00, id: "re_2")
    assert_equal [ :refunded ], sync.(first)
    assert_equal [ :refunded ], sync.(first, second)
    assert_empty sync.(first), "an older copy, without the second"
    assert_equal 200_00, on(bill) { _1.amount_refunded_cents }
    assert_equal [ :failed ], sync.(first.merge("status" => "failed"), second)
    assert_empty sync.(first, second), "an older copy, from before it failed"
    on(bill) do |it|
      assert_equal [ 100_00, 100_00 ], [ it.amount_refunded_cents, it.refund_review_cents ]
      assert_equal({ "re_1" => true, "re_2" => false }, it.refunds.to_h { [ _1.provider_refund_id, _1.failed? ] })
    end
    assert_empty sync.(provider_refund(50_00, id: "re_3", status: "failed"), first.merge("status" => "failed"), second), "one that failed before we heard of it"
    assert_equal [ :refunded ], sync.(first.merge("status" => "failed"), second, provider_refund(30_00, id: "re_4"))
    assert_equal 130_00, on(bill) { _1.amount_refunded_cents }
  end

  test "refunds counted before they were kept stay as they were, and one that then fails comes off once" do
    bill = invoice
    card = pay_by_card(bill, 1000_00)
    as_business(@business) { card.update_columns(refunded_cents: 150_00, updated_at: 1.day.ago) && bill.reload.apply_payments! }
    assert_equal [ [ "partially_paid", 150_00 ], 0 ], [ due(bill), review(bill) ]
    old, gone, new = provider_refund(100_00, id: "re_1", created: 3.days.ago), provider_refund(50_00, id: "re_2", created: 2.days.ago), provider_refund(20_00, id: "re_3")
    assert_equal [ :refunded, :failed ], on(bill) { _1.sync_refunds!(card.reload, [ old, gone.merge("status" => "failed"), new ]) }
    assert_equal [ [ "partially_paid", 100_00 ], 20_00 ], [ due(bill), review(bill) ]
    assert_empty on(bill) { _1.sync_refunds!(card.reload, [ old, gone.merge("status" => "failed"), new ]) }
  end

  test "a dispute stops a reminder already waiting, but never the part they were told to pay again" do
    bill = invoice(due_on: @today, issued_on: @today)
    rule = as_business(@business) { AutomationRule.create!(name: "Chase", trigger: "invoice_overdue", actions: [ { "type" => "notify_team", "team" => "office" } ]) }
    card = pay_by_card(bill, 1000_00)
    run = as_business(@business) { Automation.start(rule, bill.reload) }
    reported(bill, card, 300_00)
    decide(bill, "dispute", amount_cents: 100_00)
    assert_equal "skipped", as_business(@business) { run.reload.status }
    decide(bill, "still_owed", amount_cents: 100_00, due_on: @today + 1)
    decide(bill, "dispute")
    as_business(@business) do
      rule.update_columns(created_at: 30.days.ago)
      bill.reload.update_columns(issued_on: @today - 9, due_on: @today - 1)
      assert_equal [ bill.id ], Automation.overdue_without_run(rule, @business).pluck(:id)
    end
  end

  test "a dispute never starts a reminder again that the review skipped" do
    bill = invoice(due_on: @today, issued_on: @today)
    rule = as_business(@business) { AutomationRule.create!(name: "Chase", trigger: "invoice_overdue", actions: [ { "type" => "notify_team", "team" => "office" } ]) }
    card = pay_by_card(bill, 1000_00)
    run = as_business(@business) { Automation.start(rule, bill.reload) }
    reported(bill, card, 300_00)
    as_business(@business) { Automation.perform(run.reload) }
    decide(bill, "dispute")
    as_business(@business) do
      rule.update_columns(created_at: 30.days.ago)
      bill.reload.update_columns(issued_on: @today - 9, due_on: @today - 1)
      assert_empty Automation.overdue_without_run(rule, @business).to_a
    end
  end

  test "an old failed refund is never taken for the live one that was counted" do
    bill = invoice
    card = pay_by_card(bill, 1000_00)
    as_business(@business) { card.update_columns(refunded_cents: 100_00, updated_at: 1.day.ago) && bill.reload.apply_payments! }
    list = [ provider_refund(100_00, id: "re_1", status: "failed", created: 3.days.ago), provider_refund(100_00, id: "re_2", created: 2.days.ago) ]
    assert_empty on(bill) { _1.sync_refunds!(card.reload, list) }
    assert_equal [ [ "partially_paid", 100_00 ], 0 ], [ due(bill), review(bill) ]
  end

  test "payment automations don't run for an invoice under review or refunded in full" do
    bill = invoice
    card = pay_by_card(bill, 1000_00)
    rule = as_business(@business) { AutomationRule.create!(name: "Thanks", trigger: "payment_received", conditions: { "paid_in_full" => "1" }, actions: [ { "type" => "notify_team", "team" => "office" } ]) }
    reason = -> { as_business(@business) { Automation.skip_reason(AutomationRun.new(rule:, trigger: rule.trigger, subject: card.reload, business: @business), rule) } }
    assert_nil reason.call
    reported(bill, card, 1000_00)
    assert_equal Automation::UNDER_REVIEW, reason.call
    decide(bill, "owed_back")
    assert_equal "The invoice was refunded.", reason.call
  end

  test "a recorded refund: what it needs, what it can't be, and cancelling one that never happened" do
    bill = invoice
    cash = pay(bill, "400")
    errors = ->(amount: "50", kind: "owed_back", **more) { on(bill) { _1.record_refund!(cash.reload, by: @owner, amount:, kind:, refunded_on: @today, reason: "x", **more).errors.full_messages } }
    assert_match "more than what's left of this payment ($400.00)", errors.(amount: "400.01").first
    assert_match "more than zero", errors.(amount: "0").first
    assert_match "Say what the refund was for", errors.(kind: nil).first
    assert_match "missing", errors.(kind: "still_owed").first
    assert_match "can't be in the future", errors.(refunded_on: @today + 1).first
    assert_match "Say why", errors.(reason: "").first
    assert_equal 0, on(bill) { _1.amount_refunded_cents }

    refund(bill, cash, "100", "owed_back")
    assert_equal [ "partially_paid", 600_00 ], due(bill), "$1,000 less a $100 credit, less $300 kept"
    on(bill) { |it| assert_match "can't be less than what's been refunded ($100.00)", it.change_payment!(cash.reload, by: @owner, reason: "x", amount: "99").errors.full_messages.first }
    assert_match "has a refund", assert_raises(ArgumentError) { on(bill) { _1.delete_payment!(cash.reload, by: @owner, reason: "x") } }.message
    on(bill) { _1.cancel_refund!(the_refund(bill), reason: "Never cashed", by: @owner) }
    assert_equal [ "partially_paid", 600_00 ], due(bill)
    assert_equal [ 400_00, 0 ], on(bill) { [ _1.amount_paid_cents, _1.refund_credit_cents ] }
  end

  test "a deposit refunded after it came off an invoice is billed back as PAY-07 does; only the rest is reviewed" do
    quote = as_business(@business) do
      Quote.start(client: @client).tap do |it|
        it.tax_rates = []
        it.sync_line_items([ { "key" => "r", "name" => "Roof", "quantity" => "2", "unit_price" => "100", "taxable" => "0" } ])
        it.save!
        it.mark_sent!(by: @owner, channel: "link")
        it.record_response!(:approve, by: @owner, signer_name: "Pat Lee", message: "By phone")
      end
    end
    deposit = as_business(@business) { QuoteDeposits.take!(quote, kind: "amount", value: "150", by: @owner).tap { _1.mark_sent!(by: @owner, channel: "link") } }
    card = pay_by_card(deposit, 150_00)
    as_business(@business) do
      job = quote.reload.jobs.first || Job.from_quote!(quote, by: @owner)
      job.line_items.first.update_columns(quantity: 1)
      job.update_columns(status: "completed", completed_at: Time.current)
      Invoice.from_job!(job.reload, by: @owner).tap { _1.reload.mark_sent!(by: @owner, channel: "link") }
    end
    reported(deposit, card, 150_00)
    on(deposit) { |it| assert_equal [ 100_00, 50_00, 0 ], [ it.deposit_refunded_applied_cents, it.refund_review_cents, it.balance.cents ] }
    decide(deposit, "owed_back")
    on(deposit) { |it| assert_equal [ 50_00, 0, 0 ], [ it.refund_credit_cents, it.refund_review_cents, it.balance.cents ] }
    assert_equal 0, as_business(@business) { quote.reload.progress.totals.refunded }, "a deposit's refund never counts as the work's"
  end
end
