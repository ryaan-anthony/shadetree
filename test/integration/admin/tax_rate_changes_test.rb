require "test_helper"

# #586: a tax rate's percent edited: one rate per name on a draft, an explicit "Use the new rate",
# no double tax from an old tab, the rate's history, and a name that says another percent.
class Admin::TaxRateChangesTest < ActionDispatch::IntegrationTest
  setup do
    @business = businesses(:one)
    sign_in users(:one)
    post switch_admin_business_path, params: { business: @business.uid }
    as_business(@business) do
      TaxRate.delete_all
      @county = TaxRate.create!(name: "County", percent: "1")
      @maria = Client.create!(display_name: "Maria Lopez", contact_methods_attributes: [ { kind: "phone", value: "5550100100" } ],
                              properties_attributes: [ { address_line1: "12 Elm St", billing: true } ])
      @quote = Quote.start(client: @maria)
      @quote.sync_line_items([ { "key" => "a", "name" => "Mowing", "quantity" => "1", "unit_price" => "100", "taxable" => "1" } ])
      @quote.save!
    end
  end

  def fresh(record) = as_business(@business) { record.reload }

  def builder_params(quote, **fields)
    { quote: { lock_version: quote.lock_version, client: @maria.uid, **fields } }
  end

  test "editing the percent keeps the rate and records who changed it and when" do
    patch admin_tax_rate_path(@county), params: { tax_rate: { name: "County", percent: "1.5" } }
    assert_redirected_to admin_tax_rates_path
    assert_match "Drafts with the old rate offer the new one", flash[:notice]
    as_business(@business) do
      assert_equal 1, TaxRate.count, "the same rate, not archived and replaced"
      change = @county.percent_changes.sole
      assert_equal [ 1, 1.5, users(:one) ], [ change.from_percent, change.to_percent, change.changed_by ]
    end

    patch admin_tax_rate_path(@county), params: { tax_rate: { name: "County", applies_by_default: "0" } }
    assert_equal 1, as_business(@business) { @county.percent_changes.count }, "only a percent change is history"

    get edit_admin_tax_rate_path(@county)
    assert_select "#tax-rate-history li", /Changed from 1% to 1.5% on .* by/
  end

  test "a name that says another percent warns, but saves" do
    patch admin_tax_rate_path(@county), params: { tax_rate: { name: "County 1%", percent: "1.5" } }
    assert_redirected_to admin_tax_rates_path
    assert_match "Its name says 1% but it charges 1.5%", flash[:notice]
    get edit_admin_tax_rate_path(@county)
    assert_select "#tax-rate-name-warning", /The name says 1% but the rate is 1.5%/

    post admin_tax_rates_path, params: { tax_rate: { name: "City 2%", percent: "2" } }
    assert_no_match "name says", flash[:notice]
  end

  test "a draft with the old percent shows one County, with an explicit offer of the new one" do
    as_business(@business) { @county.update!(percent: "1.5") }
    get edit_admin_quote_path(@quote)
    assert_select "#quote_tax_rates input[type=checkbox]", 1
    assert_select "#quote_tax_rates input[type=checkbox][value='County|1.0'][checked]"
    assert_select "#tax-rate-update-county button", "Use the new rate (1.5%, was 1%)"
    assert_equal [ "1.0" ], fresh(@quote).tax_rates.map { _1["percent"].to_d.to_s("F") }, "not changed by opening it"

    patch update_tax_rates_admin_quote_path(@quote), params: { lock_version: fresh(@quote).lock_version, rate: "County" }
    assert_redirected_to edit_admin_quote_path(@quote)
    assert_equal "County rate is now 1.5% (was 1%). Updated.", flash[:notice]
    assert_equal [ BigDecimal("1.5") ], fresh(@quote).tax_rate_list.map(&:percent)
    follow_redirect!
    assert_select "#tax-rate-update-county", 0
    assert_select "#quote_tax_rates input[type=checkbox][value='County|1.5'][checked]"
  end

  test "the offer is refused from a stale tab, and works on invoices" do
    as_business(@business) { @county.update!(percent: "1.5") }
    patch update_tax_rates_admin_quote_path(@quote), params: { lock_version: 99 }
    assert_match "changed in another tab", flash[:alert]

    invoice = as_business(@business) do
      Invoice.create!(client: @maria, tax_rates: [ { "name" => "County", "percent" => "1" } ])
    end
    get edit_admin_invoice_path(invoice)
    assert_select "#tax-rate-update-county button", /Use the new rate/
    patch update_tax_rates_admin_invoice_path(invoice), params: { lock_version: fresh(invoice).lock_version }
    assert_equal [ BigDecimal("1.5") ], fresh(invoice).tax_rate_list.map(&:percent)
  end

  test "ticking a rate at its old and new percent keeps only the current one and says so" do
    as_business(@business) { @county.update!(percent: "1.5") }
    patch admin_quote_path(@quote), params: builder_params(fresh(@quote), tax_rates: [ "", "County|1.0", "County|1.5" ]), as: :turbo_stream
    assert_response :success
    assert_equal [ BigDecimal("1.5") ], fresh(@quote).tax_rate_list.map(&:percent)
    assert_match "County was checked twice, at 1% and 1.5%. Kept 1.5% only", response.body
  end

  test "a draft already holding a rate twice charges it once, says so, and saves it once (review SF1)" do
    as_business(@business) do
      @county.update!(percent: "14")
      @quote.update_columns(tax_rates: [ { "name" => "County", "percent" => "13" }, { "name" => "County", "percent" => "14" } ])
      @quote.reload
      assert_equal 14_00, @quote.totals.tax_total.cents, "not $27.00 on the $100 line"
      assert_equal [ BigDecimal("14") ], @quote.tax_rate_list.map(&:percent)
    end
    get edit_admin_quote_path(@quote)
    assert_select "#tax-rate-doubled-county", /County was on this quote twice, at 13% and 14%. Only 14% is charged./
    assert_select "#quote_tax_rates input[type=checkbox]", 1

    patch admin_quote_path(@quote), params: builder_params(fresh(@quote), title: "Mowing"), as: :turbo_stream
    assert_response :success
    assert_equal [ { "name" => "County", "percent" => "14.0" } ], fresh(@quote).tax_rates

    sent = as_business(@business) do
      Invoice.create!(client: @maria).tap { _1.update_columns(status: "sent", tax_rates: [ { "name" => "County", "percent" => "13" }, { "name" => "County", "percent" => "14" } ]) }
    end
    assert_equal 2, fresh(sent).tax_rate_list.size, "a sent document charges what it was sent with"
  end

  test "an archived rate on an old draft stays" do
    as_business(@business) { @county.archive! }
    get edit_admin_quote_path(@quote)
    assert_select "#quote_tax_rates input[type=checkbox][value='County|1.0'][checked]"
    assert_select "[id^=tax-rate-update]", 0
  end

  test "another business's rates and drafts aren't found" do
    theirs = as_business(businesses(:two)) do
      client = Client.create!(display_name: "Theirs", contact_methods_attributes: [ { kind: "phone", value: "5550100199" } ])
      [ TaxRate.create!(name: "Theirs", percent: "2"), Quote.start(client:) ]
    end
    assert_not_found_across_businesses { get edit_admin_tax_rate_path(theirs.first) }
    assert_not_found_across_businesses { patch update_tax_rates_admin_quote_path(theirs.last), params: { lock_version: 0 } }
  end
end
