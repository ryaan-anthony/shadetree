require "test_helper"

# #587: number entry on the builders, the job form, completing and logging work: friendly errors,
# never a 500; large values confirmed; rounding said; the progress box's unit.
class Admin::NumberEntryTest < ActionDispatch::IntegrationTest
  setup do
    @business = businesses(:one)
    sign_in users(:one)
    post switch_admin_business_path, params: { business: @business.uid }
    as_business(@business) do
      @maria = Client.create!(display_name: "Maria Lopez", contact_methods_attributes: [ { kind: "phone", value: "5550100100" } ],
                              properties_attributes: [ { address_line1: "12 Elm St", billing: true } ])
      @quote = Quote.start(client: @maria)
      @job = Job.create!(client: @maria, property: @maria.primary_property, title: "Gutters")
      @job_line = @job.line_items.create!(name: "Gutters", quantity: 1, unit_price: "80", position: 0)
    end
  end

  def fresh(record) = as_business(@business) { record.reload }

  def save_line(line)
    patch admin_quote_path(@quote), params: { quote: { lock_version: fresh(@quote).lock_version, lines_present: "1", client: @maria.uid,
                                                       lines: { "0" => { key: "a", name: "Mowing", quantity: "1", unit_price: "10", confirm_large: "" }.merge(line) } } }, as: :turbo_stream
  end

  test "a decimal-comma price is refused with how to type it" do
    save_line(unit_price: "12,50")
    assert_response :unprocessable_content
    assert_match "Mowing: Unit price has a decimal comma. Use a dot for cents, like 12.50", response.body
    assert_empty as_business(@business) { @quote.reload.line_items.to_a }
  end

  test "a tiny quantity is refused and a rounded one says so" do
    save_line(quantity: "0.00001")
    assert_response :unprocessable_content
    assert_match "Quantity is too small: use at least 0.0001", response.body

    save_line(quantity: "0.666667")
    assert_response :success
    assert_match "Rounded to 0.6667", response.body
    assert_equal BigDecimal("0.6667"), as_business(@business) { @quote.reload.line_items.sole }.quantity
  end

  test "a price over $1,000,000 asks, and saves once confirmed for that price" do
    save_line(unit_price: "99999999")
    assert_response :unprocessable_content
    assert_match "Is $99,999,999.00 right?", response.body
    assert_match %(name="quote[lines][0][confirm_large]" value="9999999900|1.0"), response.body
    assert_match(/target="line-checks-a">.*role="alert".*Is \$99,999,999.00 right\?/m, response.body, "the question is beside its box (review SF2)")
    assert_empty as_business(@business) { @quote.reload.line_items.to_a }

    save_line(unit_price: "99999999", confirm_large: "9999999900|1.0")
    assert_response :success
    assert_equal 99_999_999_00, as_business(@business) { @quote.reload.line_items.sole }.unit_price_cents

    save_line(unit_price: "99999999", confirm_large: "")
    assert_response :success, "unchanged, so not asked again"
  end

  test "the job form asks before a quantity over 100,000" do
    params = { job: { title: "Gutters", line_items_attributes: { "0" => { id: @job_line.id, name: "Gutters", quantity: "150000", unit_price: "80", confirm_large: "" } } } }
    patch admin_job_path(@job), params: params
    assert_response :unprocessable_content
    assert_select ".error-text", /Is 150,000 right\?/
    assert_select "input[type=checkbox][name='job[line_items_attributes][0][confirm_large]']"

    params[:job][:line_items_attributes]["0"][:confirm_large] = "8000|150000.0"
    patch admin_job_path(@job), params: params
    assert_redirected_to admin_job_path(@job)
    assert_equal 150_000, fresh(@job_line).quantity
  end

  test "completing with a huge done quantity is refused plainly, never a 500" do
    patch complete_admin_job_path(@job), params: { done: { @job_line.id => "999999999" } }
    assert_redirected_to admin_job_path(@job)
    assert_equal "Gutters: 999999999 is too large. Use less than 1,000,000.", flash[:alert]
    assert_not_equal "completed", fresh(@job).status

    patch complete_admin_job_path(@job), params: { done: { @job_line.id => "0.00001" } }
    assert_match "is too small. Use at least 0.0001", flash[:alert]
  end

  test "completing with a done quantity over 100,000 opens the dialog again to confirm" do
    patch complete_admin_job_path(@job), params: { done: { @job_line.id => "500000" } }
    assert_redirected_to admin_job_path(@job)
    assert_nil flash[:alert]
    follow_redirect!
    assert_select "[data-modal-open-value=true] #job-complete"
    assert_select "#job-complete", /Completing is final: anything not done stays off this job\. You can reopen it until it's invoiced\./ # PLT-25
    assert_select "#job-complete-confirm", /Is 500,000 for Gutters right\?/
    assert_select "#job-complete input[name='done[#{@job_line.id}]'][value='500000']"
    assert_not_equal "completed", fresh(@job).status

    patch complete_admin_job_path(@job), params: { done: { @job_line.id => "500000" }, confirm_large: "1" }
    assert_equal "completed", fresh(@job).status
    assert_equal 500_000, fresh(@job_line).quantity
  end

  test "a huge price for a line added on site is refused at Complete, and typed prices survive the confirm (review SF3, nit 1)" do
    site = as_business(@business) { @job.line_items.create!(name: "Stump", quantity: 1, unit_price_cents: 0, price_pending: true, position: 1) }
    patch complete_admin_job_path(@job), params: { done: { @job_line.id => "1", site.id => "1" }, prices: { site.id => "999999999999" } }
    assert_redirected_to admin_job_path(@job)
    assert_equal "Stump: unit price is too large.", flash[:alert]
    assert_not_equal "completed", fresh(@job).status

    patch complete_admin_job_path(@job), params: { done: { @job_line.id => "500000", site.id => "1" }, prices: { site.id => "45" } }
    follow_redirect!
    assert_select "#job-complete input[name='prices[#{site.id}]'][value='45']"
  end

  test "the bulk prices page asks before a price over $1,000,000 (review nit 3)" do
    item = as_business(@business) { CatalogItem.create!(name: "Estate clearing") }
    patch admin_catalog_prices_path, params: { prices: { item.uid => "2000000" } }
    assert_response :unprocessable_content
    assert_select "#price_#{item.uid}_error", /Is \$2,000,000.00 right\?/
    assert_select "input[type=checkbox][name='confirm_large[#{item.uid}]'][value='200000000']"

    patch admin_catalog_prices_path, params: { prices: { item.uid => "2000000" }, confirm_large: { item.uid => "200000000" } }
    assert_redirected_to admin_catalog_items_path
    assert_equal 200_000_000, fresh(item).unit_price_cents
  end

  test "logging a huge amount of work is refused plainly, never a 500" do
    rows = { "#{@job_line.id}-#{users(:one).id}-0" => "999999999" }
    as_business(@business) { WorkEntry.create!(job: @job, job_line_item: @job_line, user: users(:one), quantity: 1) }
    patch work_log_admin_job_path(@job), params: { log: rows }
    assert_match "Gutters: 999999999 is too large", flash[:alert]
  end

  test "a progress invoice's quantity box says it counts units and points to the percent box (R3-25)" do
    @business.update!(auto_create_jobs: false)
    invoice = as_business(@business) do
      quote = Quote.start(client: @maria)
      quote.sync_line_items([ { "key" => "r", "name" => "Roof", "quantity" => "1", "unit_price" => "1000" } ])
      quote.save!
      quote.update_columns(status: "approved")
      WorkBilling.bill_progress!(quote.reload, by: users(:one))
    end
    get edit_admin_invoice_path(invoice)
    assert_select "#progress-qty-help", /Qty counts units of each line, not a percent.*Bill this much of what's left \(%\)/m
    assert_select "input[id^=line-qty-][aria-describedby=progress-qty-help]"
  end

  test "another business's job isn't found" do
    theirs = as_business(businesses(:two)) do
      Job.create!(client: Client.create!(display_name: "Theirs", contact_methods_attributes: [ { kind: "phone", value: "5550100199" } ]), title: "Theirs")
    end
    assert_not_found_across_businesses { patch complete_admin_job_path(theirs), params: { done: {}, confirm_large: "1" } }
  end
end
