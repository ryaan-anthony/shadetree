require "test_helper"

# PAY-07 with JOB-10: a recurring quote's deposits come off its visits' invoices, and what the visits
# still to come won't use is said ahead (owner, 2026-12-26), never while there's always another visit.
class SeriesDepositsTest < ActiveSupport::TestCase
  setup do
    @business = businesses(:one)
    @owner = users(:one)
    travel_to Time.utc(2027, 1, 4, 15) # Mon, Jan 4, 2027, 10 am in New York
  end

  # Mowing at $100 a week, no tax.
  def recurring_quote!(ends:, count: nil)
    @quote = as_business(@business) do
      client = Client.create!(display_name: "Pat Lee", contact_methods_attributes: [ { kind: "phone", value: "5550100100" } ], properties_attributes: [ { address_line1: "4 Oak Rd", billing: true } ])
      quote = Quote.start(client:, created_by: @owner)
      quote.tax_rate_list = []
      quote.sync_line_items([ { "key" => "m", "name" => "Mowing", "quantity" => "1", "unit_price" => "100" } ])
      quote.build_series(frequency: "weekly", starts_on: Date.new(2027, 1, 7), ends:, occurrences_count: count, timing: "window", start_time: "08:00", window_end_time: "10:00",
                         duration_minutes: 90, crew_ids: [ @owner.id ])
      quote.save!
      quote.mark_sent!(by: @owner, channel: "link")
      quote.record_response!(:approve, by: @owner, signer_name: "Pat Lee", message: "By phone")
      quote.reload
    end
  end

  def deposit!(value)
    as_business(@business) do
      deposit = QuoteDeposits.take!(@quote.reload, kind: "amount", value:, by: @owner)
      deposit.mark_sent!(by: @owner, channel: "link")
      deposit.reload.record_payment!(by: @owner, amount: value, received_on: @business.today, payment_method: "cash")
    end
  end

  def jobs = as_business(@business) { @quote.reload.series.jobs.order(:occurrence).to_a }
  def summary = as_business(@business) { QuoteDeposits.new(@quote.reload).summary }
  def figures = summary.then { [ _1.to_come_off, _1.spare, _1.unused ] }

  def bill!(job)
    as_business(@business) do
      job.reload.complete!(by: @owner)
      Invoice.from_job!(job.reload, by: @owner).mark_sent!(by: @owner, channel: "link")
    end
  end

  test "with an end: the visits left use it, and what they won't is said before the last one" do
    recurring_quote!(ends: "count", count: 3)
    deposit!("250")
    assert_equal [ 250_00, 0, 0 ], figures, "three visits at $100"
    as_business(@business) { jobs.second.cancel!(by: @owner) }
    assert_equal [ 200_00, 50_00, 0 ], figures, "two visits left"
    bill!(jobs.first)
    assert_equal [ 100_00, 50_00, 0 ], figures
    bill!(jobs.third)
    assert_equal [ 0, 0, 50_00 ], figures, "nothing left to come"
  end

  test "with no end there's always another visit, so nothing is said" do
    recurring_quote!(ends: "never")
    deposit!("100")
    as_business(@business) { jobs.each { _1.cancel!(by: @owner) } }
    assert_equal [ 100_00, 0, 0 ], figures
  end
end
