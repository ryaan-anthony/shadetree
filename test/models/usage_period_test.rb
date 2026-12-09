require "test_helper"

# BIL-02: usage periods (calendar months in the business's zone on Free, the billing cycle on
# a paid plan), counting once per quote, plan changes mid-period, history and tenancy.
class UsagePeriodTest < ActiveSupport::TestCase
  setup do
    @business = businesses(:one) # America/New_York
    @owner = users(:one)
  end

  def quote
    Tenancy.with_business(@business) do
      client = Client.create!(display_name: "Maria #{SecureRandom.hex(2)}", contact_methods_attributes: [ { kind: "phone", value: "555010#{rand(1000..9999)}" } ])
      Quote.start(client:).tap do |quote|
        quote.sync_line_items([ { "key" => "a", "name" => "Work", "quantity" => "1", "unit_price" => "100" } ])
        quote.save!
      end
    end
  end

  test "free plans count the calendar month in the business's time zone" do
    # 11pm Oct 31 in New York is already Nov 1 in UTC: it's October here.
    period = UsagePeriod.for(@business, at: Time.utc(2026, 11, 1, 3, 0))
    assert_equal Time.find_zone("America/New_York").local(2026, 10, 1), period.starts_at
    assert_equal Date.new(2026, 11, 1), period.resets_on
    feb = UsagePeriod.for(@business, at: Time.utc(2027, 2, 14))
    assert_equal [ Date.new(2027, 2, 1), Date.new(2027, 3, 1) ], [ feb.starts_at.to_date, feb.resets_on ]
  end

  test "paid plans count their billing cycle in UTC from the anchor, the 31st renewing at month end" do
    anchor = Time.utc(2026, 1, 31, 15)
    @business.update!(plan: plans(:starter), billing_cycle_anchor: anchor)
    span = ->(at) { UsagePeriod.for(@business, at:).then { [ _1.starts_at.utc, _1.ends_at.utc ] } }
    assert_equal [ anchor, Time.utc(2026, 2, 28, 15) ], span.(Time.utc(2026, 2, 15))
    assert_equal [ Time.utc(2026, 2, 28, 15), Time.utc(2026, 3, 31, 15) ], span.(Time.utc(2026, 3, 30))
    assert_equal [ Time.utc(2026, 4, 30, 15), Time.utc(2026, 5, 31, 15) ], span.(Time.utc(2026, 5, 2))
    assert UsagePeriod.for(@business, at: Time.utc(2026, 5, 2)).billing_cycle?
    # Daylight saving and a change of time zone don't move it.
    assert_equal [ Time.utc(2026, 6, 30, 15), Time.utc(2026, 7, 31, 15) ], span.(Time.utc(2026, 7, 15))
    @business.update!(timezone: "UTC")
    assert_equal [ Time.utc(2026, 6, 30, 15), Time.utc(2026, 7, 31, 15) ], span.(Time.utc(2026, 7, 15))
    @business.update!(plan: plans(:free))
    assert_not UsagePeriod.for(@business, at: Time.utc(2026, 4, 15)).billing_cycle?
    assert_equal Date.new(2026, 5, 1), UsagePeriod.for(@business, at: Time.utc(2026, 4, 15)).resets_on, "back on Free: calendar months"
  end

  test "before the anchor, calendar months; the month the cycles start in ends at the anchor" do
    anchor = Time.find_zone("America/New_York").local(2026, 3, 10, 9)
    @business.update!(plan: plans(:starter), billing_cycle_anchor: anchor)
    feb = UsagePeriod.for(@business, at: Time.utc(2026, 2, 10))
    assert_equal [ Date.new(2026, 2, 1), Date.new(2026, 3, 1), false ], [ feb.starts_at.to_date, feb.resets_on, feb.billing_cycle? ]
    march = UsagePeriod.for(@business, at: Time.utc(2026, 3, 5))
    assert_equal [ Date.new(2026, 3, 1), anchor ], [ march.starts_at.to_date, march.ends_at ]
    history = UsagePeriod.for(@business, at: Time.utc(2026, 5, 20)).history(count: 5)
    assert_equal [ true, true, true, false, false ], history.map(&:billing_cycle?)
    assert_equal anchor, history[2].starts_at
    assert_equal anchor, history[3].ends_at
  end

  test "a quote (and its client) counts once however often it's sent; a plan change keeps the period's usage" do
    first, second = quote, quote
    Tenancy.with_business(@business) do
      first.mark_sent!(by: @owner, channel: "link")
      first.mark_sent!(by: @owner, channel: "link")
      first.revise!(by: @owner)
      first.mark_sent!(by: @owner, channel: "link")
      second.mark_sent!(by: @owner, channel: "email", recipient: "m@example.com")
    end
    assert_equal 2, @business.entitlements.used(:clients_served)
    assert_equal 8, @business.entitlements.remaining(:clients_served)
    @business.update!(plan: plans(:starter))
    entitlements = @business.reload.entitlements
    assert_equal [ 2, 28 ], [ entitlements.used(:clients_served), entitlements.remaining(:clients_served) ], "same usage, the new limit"
  end

  test "history keeps earlier periods; another business's sends never count; counting is one query" do
    travel_to Time.utc(2026, 9, 10) do
      Tenancy.with_business(@business) { quote.then { UsageEvent.record!("quote_sent", _1, client: _1.client, at: 3.months.ago) } }
      Tenancy.with_business(businesses(:two)) do
        client = Client.create!(display_name: "Theirs", contact_methods_attributes: [ { kind: "phone", value: "5550109999" } ])
        UsageEvent.record!("quote_sent", Quote.start(client:), client:)
      end
      history = UsagePeriod.for(@business).history(count: 24)
      assert_equal 24, history.size
      assert_equal [ 0, 0, 0, 1 ], history.first(4).map(&:clients_served)
      assert_equal Date.new(2026, 6, 1), history[3].starts_at.to_date
      queries = 0
      callback = ->(*, payload) { queries += 1 unless payload[:name] == "SCHEMA" }
      ActiveSupport::Notifications.subscribed(callback, "sql.active_record") { UsagePeriod.for(@business).clients_served }
      assert_equal 1, queries
    end
  end
end
