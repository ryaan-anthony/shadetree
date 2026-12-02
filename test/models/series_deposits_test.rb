require "test_helper"

# PAY-07 with JOB-10: a recurring quote's deposits. The cap is the series' Still expected less
# deposits not yet applied; each visit's invoice takes them oldest first; Billed and Still expected
# stay before deposits; once every visit is billed and paid, net paid is the work's total.
class SeriesDepositsTest < ActiveSupport::TestCase
  setup do
    @business = businesses(:one)
    @owner = users(:one)
    travel_to Time.utc(2027, 1, 4, 15) # Mon, Jan 4, 2027, 10 am in New York
    @today = Date.new(2027, 1, 4)
  end

  # Lawn care, $100 a visit, untaxed, weekly.
  def recurring_quote(ends: "count", count: 4)
    @quote = as_business(@business) do
      client = Client.create!(display_name: "Pat Lee", contact_methods_attributes: [ { kind: "phone", value: "5550100100" } ],
                              properties_attributes: [ { address_line1: "4 Oak Rd", billing: true } ])
      quote = Quote.start(client:, created_by: @owner)
      quote.title = "Lawn care"
      quote.tax_rate_list = []
      quote.sync_line_items([ { "key" => "m", "name" => "Mowing", "quantity" => "1", "unit_price" => "100" } ])
      quote.build_series(frequency: "weekly", starts_on: @today + 3, ends:, occurrences_count: (count if ends == "count"), timing: "window", start_time: "08:00",
                         window_end_time: "10:00", duration_minutes: 60, crew_ids: [ @owner.id ])
      quote.save!
      quote.mark_sent!(by: @owner, channel: "link")
      quote.record_response!(:approve, by: @owner, signer_name: "Pat Lee", message: "By phone")
      quote.reload
    end
  end

  def jobs = as_business(@business) { @quote.reload.series.jobs.reload.order(:occurrence).to_a }
  def figures = as_business(@business) { SeriesProgress.new(@quote.reload.series).totals }
  def room = as_business(@business) { QuoteDeposits.new(@quote.reload).room_cents }
  def summary = as_business(@business) { QuoteDeposits.new(@quote.reload).summary.to_h }
  def due(invoice) = as_business(@business) { invoice.reload.total_cents }
  def resave(invoice) = as_business(@business) { invoice.reload.save! && invoice.reload }
  def deposit!(value) = as_business(@business) { QuoteDeposits.take!(@quote.reload, kind: "amount", value: value.to_s, by: @owner) }
  def send!(invoice) = as_business(@business) { invoice.reload.mark_sent!(by: @owner, channel: "link") && invoice.reload }
  def pay!(invoice) = as_business(@business) { invoice.reload.record_payment!(by: @owner, amount: invoice.reload.balance.to_s, received_on: @business.today, payment_method: "cash") && invoice.reload }
  def bill!(job) = as_business(@business) { job.reload.complete!(by: @owner) && Invoice.from_job!(job.reload, by: @owner) }
  def credits(invoice) = as_business(@business) { invoice.reload.credits.select(&:after_tax?).map { [ _1.kind, _1.source_invoice.number, _1.amount_cents ] } }

  # Pays every balance until nothing is owed: net paid is the work's total.
  def settle!(work_total)
    as_business(@business) do
      10.times do
        owing = Invoice.where(client_id: @quote.client_id, status: Invoice::OUTSTANDING).order(:id).select { _1.balance.positive? }
        break if owing.empty?

        owing.each { _1.record_payment!(by: @owner, amount: _1.balance.to_s, received_on: @business.today, payment_method: "cash") }
      end
      assert_equal 0, SeriesProgress.new(@quote.reload.series).totals.still_expected
      assert_equal work_total, Payment.where(invoice_id: Invoice.where(client_id: @quote.client_id).select(:id)).counted_sum.to_i, "net paid = the work's total"
    end
  end

  test "the cap is the series' Still expected less deposits not yet applied" do
    recurring_quote(count: 4)
    assert_equal 400_00, room
    error = assert_raises(QuoteDeposits::Refused) { deposit!("450") }
    assert_equal "A deposit on #{@quote.number} can be at most $400.00: what's still expected, less deposits not yet applied.", error.message
    pay!(send!(deposit!("150")))
    assert_equal 250_00, room
    send!(bill!(jobs.first))
    assert_equal [ 100_00, 300_00 ], figures.to_h.values_at(:billed, :still_expected), "before deposits"
    assert_equal 250_00, room, "$300 still expected less the $50 not yet applied"
  end

  test "a series with deposits nets to exactly the work total, oldest deposit first on each visit's invoice" do
    recurring_quote(count: 4)
    first = pay!(send!(deposit!("150")))
    second = pay!(send!(deposit!("80")))
    one, two, three, four = jobs.map { bill!(_1) }
    assert_equal [ [ "deposit", first.number, 100_00 ] ], credits(one)
    send!(one)
    assert_equal [ [ "deposit", first.number, 50_00 ], [ "deposit", second.number, 50_00 ] ], credits(resave(two))
    send!(two)
    assert_equal [ [ [ "deposit", second.number, 30_00 ] ], 70_00 ], [ credits(resave(three)), due(three) ]
    send!(three)
    assert_empty credits(resave(four))
    send!(four)
    t = figures
    assert_equal [ 400_00, 0 ], [ t.billed, t.still_expected ], "Billed is what the visits charged, before deposits"
    assert_equal [ 230_00, 230_00, 0 ], summary.values_at(:paid, :applied, :left)
    settle!(400_00)
  end

  test "a refund after a visit applied the deposit is taken back on the next visit" do
    recurring_quote(count: 2)
    deposit = send!(deposit!("100"))
    payment = as_business(@business) { deposit.reload.record_online_payment!(intent_id: "pi_series", amount_cents: 100_00, currency: "usd").first }
    send!(bill!(jobs.first))
    as_business(@business) { deposit.reload.reflect_refund!(payment.reload, refunded_cents: 100_00) }
    assert_equal [ "paid", 0 ], as_business(@business) { [ deposit.reload.status, deposit.balance.cents ] }
    last = bill!(jobs.second)
    assert_equal [ [ "take_back", deposit.number, 100_00 ] ], credits(last)
    send!(last)
    settle!(200_00)
  end

  test "an unpaid deposit is flagged when a visit's invoice bills the last of the series" do
    recurring_quote(count: 2)
    deposit = send!(deposit!("100"))
    send!(bill!(jobs.first))
    last = bill!(jobs.second)
    assert_equal [ deposit.id ], as_business(@business) { QuoteDeposits.new(@quote.reload).unpaid_when_last(last.reload).map { _1.invoice.id } }
  end

  test "with no end, still expected is the visits made so far" do
    recurring_quote(ends: "never")
    made = jobs.size
    assert_operator made, :positive?
    assert_equal made * 100_00, room
    assert as_business(@business) { QuoteDeposits.new(@quote.reload).work_to_come? }, "more visits will be made"
  end
end
