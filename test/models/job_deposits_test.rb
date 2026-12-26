require "test_helper"

# #645 (owner, D1): a job without a quote takes deposits by PAY-07's rules (JobDeposits): $ or %,
# at most the job's value less what's billed and deposits not yet applied, untaxed, due on receipt,
# and taken off the job's work invoices only for what's been paid, after tax.
class JobDepositsTest < ActiveSupport::TestCase
  setup do
    @business = businesses(:one)
    @owner = users(:one)
  end

  # Rapid Rooter: a $2,070 water heater job, 10% tax on the heater ($1,800) only: $2,250.
  def job!
    @job = as_business(@business) do
      client = Client.create!(display_name: "Sam Ray", contact_methods_attributes: [ { kind: "phone", value: "5550100101" } ])
      Job.create!(client:, title: "Water heater", tax_rates: [ { "name" => "State", "percent" => "10" } ],
                  line_items_attributes: [ { name: "Water heater", quantity: 1, unit_price: "1800", taxable: true },
                                           { name: "Labor", quantity: 2, unit_price: "135", taxable: false } ])
    end
  end

  def deposit!(value, kind: "amount") = as_business(@business) { QuoteDeposits.take!(@job.reload, kind:, value: value.to_s, by: @owner) }
  def send!(invoice) = as_business(@business) { invoice.reload.mark_sent!(by: @owner, channel: "link") && invoice.reload }
  def pay!(invoice, cents) = as_business(@business) { invoice.reload.record_payment!(by: @owner, amount: Money.new(cents, "USD").to_s, received_on: @business.today, payment_method: "cash") && invoice.reload }
  def room = as_business(@business) { QuoteDeposits.for(@job.reload).room_cents }
  def summary = as_business(@business) { QuoteDeposits.for(@job.reload).summary }
  def credits(invoice) = as_business(@business) { invoice.reload.credits.select(&:after_tax?).map { [ _1.kind, _1.source_invoice.number, _1.amount_cents ] } }

  test "a percent of the job's total or a fixed amount: one untaxed line, due on receipt, at most the job's value" do
    job!
    assert_equal 2_250_00, room
    deposit = deposit!("50", kind: "percent")
    as_business(@business) do
      assert_equal [ "deposit", 1_125_00, 0, "due_on_receipt", @job, nil ], [ deposit.kind, deposit.total_cents, deposit.tax_cents, deposit.payment_terms, deposit.job, deposit.quote ]
      assert_equal [ "Deposit for #{@job.number}" ], deposit.line_items.map(&:name)
      assert_equal "Deposit for #{@job.number}", deposit.kind_note
      assert_includes @job.reload.invoices, deposit
    end
    assert_equal 1_125_00, room, "a draft holds its room"
    error = assert_raises(QuoteDeposits::Refused) { deposit!("1200") }
    assert_equal "A deposit on #{@job.number} can be at most $1,125.00: what's still expected, minus deposits not yet taken off an invoice.", error.message
    error = assert_raises(QuoteDeposits::Refused) { deposit!("150", kind: "percent") }
    assert_equal "Take from 1% to 100% of the job's total, like 30.", error.message
  end

  test "paid, it comes off the job's work invoice after tax; unpaid it stays owed on its own; progress doesn't take it" do
    job!
    deposit = send!(deposit!("1000"))
    pay!(deposit, 500_00)
    assert_equal [ 500_00, 500_00 ], [ summary.paid, summary.left ]

    progress = as_business(@business) { WorkBilling.bill_progress!(@job.reload, by: @owner, percent: "10") }
    assert_empty credits(progress), "deposits credit work invoices only (PAY-07)"
    as_business(@business) { progress.destroy! }

    as_business(@business) { @job.reload.complete!(by: @owner) }
    invoice = as_business(@business) { Invoice.from_job!(@job.reload, by: @owner) }
    assert_equal [ [ "deposit", deposit.number, 500_00 ] ], credits(invoice), "only what's paid"
    assert_equal 2_250_00 - 500_00, as_business(@business) { invoice.reload.total_cents }
    send!(invoice)
    assert_equal [ 500_00, 0 ], [ summary.applied, summary.left ]
    assert_equal [ [ deposit.number, 500_00 ] ], as_business(@business) { QuoteDeposits.for(@job.reload).unpaid_when_last(Invoice.new(kind: "work", job: @job)).map { [ _1.invoice.number, _1.owed ] } },
                 "the rest of the deposit is still asked for on its own"
  end

  test "a deposit past what the job's work left comes to is said before the invoice goes out, from the draft's own amounts" do
    job!
    pay!(send!(deposit!("2000")), 2_000_00)
    spare = -> { summary.then { [ _1.to_come_off, _1.spare, _1.unused ] } }
    assert_equal [ 2_000_00, 0, 0 ], spare.call
    send!(as_business(@business) { WorkBilling.bill_progress!(@job.reload, by: @owner, percent: "20") })
    assert_equal [ 1_800_00, 200_00, 0 ], spare.call, "$450 of the $2,250 is billed"
    as_business(@business) { @job.reload.complete!(by: @owner) }
    draft = as_business(@business) { Invoice.from_job!(@job.reload, by: @owner) }
    assert_equal [ 1_800_00, 200_00, 0 ], spare.call
    as_business(@business) { draft.reload.set_discount("amount", "100"); draft.save! }
    charged = as_business(@business) { draft.reload.totals.charged.cents }
    assert_operator charged, :<, 1_800_00
    assert_equal [ charged, 2_000_00 - charged, 0 ], spare.call, "a discount on the draft leaves less for it to come off"
    send!(draft)
    assert_equal [ 0, 0, 2_000_00 - charged ], spare.call
  end

  test "the client's progress invoice splits the deposit as the job page does: a discounted draft, then nothing left" do
    job!
    pay!(send!(deposit!("2000")), 2_000_00)
    progress = send!(as_business(@business) { WorkBilling.bill_progress!(@job.reload, by: @owner, percent: "20") })
    agree = lambda do |message|
      row = as_business(@business) { Invoice.find(progress.id).progress_summary }
      assert_equal summary.then { [ _1.to_come_off, _1.spare + _1.unused ] }, [ row[:deposit_left].cents, row[:deposit_spare].cents ], message
    end
    as_business(@business) { @job.reload.complete!(by: @owner) }
    draft = as_business(@business) { Invoice.from_job!(@job.reload, by: @owner) }
    as_business(@business) { draft.reload.set_discount("amount", "100"); draft.save! }
    agree.call("a discount on the draft")
    send!(draft)
    agree.call("all billed")
    assert_operator summary.unused, :>, 0
  end

  test "a cancelled job's progress invoice says none of the deposit will be used" do
    job!
    pay!(send!(deposit!("900")), 900_00)
    progress = send!(as_business(@business) { WorkBilling.bill_progress!(@job.reload, by: @owner, percent: "20") })
    as_business(@business) { @job.reload.cancel!(by: @owner) }
    row = as_business(@business) { Invoice.find(progress.id).progress_summary }
    assert_equal [ 900_00, 0, 900_00 ], [ summary.unused, row[:deposit_left].cents, row[:deposit_spare].cents ]
  end

  test "a job from a quote takes its deposit on the quote; a completed job takes none" do
    job!
    as_business(@business) { @job.reload.complete!(by: @owner) }
    error = assert_raises(QuoteDeposits::Refused) { deposit!("100") }
    assert_equal "#{@job.number} is completed: a deposit is for work still to do.", error.message
  end

  test "another business's job deposits are never read" do
    job!
    send!(deposit!("100"))
    as_business(businesses(:two)) do
      assert_raises(ActiveRecord::RecordNotFound) { Job.find(@job.id) }
      assert_empty JobDeposits.new(@job).deposits
    end
  end
end
