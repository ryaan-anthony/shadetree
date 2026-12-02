require "application_system_test_case"

# PAY-07: at 360 px the Take a deposit dialog, the staff Deposits card and the client's deposit rows
# fit without scrolling sideways; the dialog takes a deposit.
class DepositsSystemTest < ApplicationSystemTestCase
  setup do
    @business = businesses(:one)
    @business.update!(auto_create_jobs: false)
    @user = users(:one)
    @quote = as_business(@business) do
      client = Client.create!(display_name: "Maria Lopez", contact_methods_attributes: [ { kind: "email", value: "maria@example.com" } ])
      quote = Quote.start(client:, created_by: @user)
      quote.title = "Cedar deck"
      quote.sync_line_items([ { "key" => "d", "name" => "Cedar deck, 12 × 16 ft, with a fairly long name for a phone", "quantity" => "1", "unit_price" => "4200" } ])
      quote.save!
      quote.mark_sent!(by: @user, channel: "link")
      quote.record_response!(:approve, by: @user, signer_name: "Maria Lopez", message: "On site")
      quote.reload
    end
  end

  def assert_fits(what)
    width, viewport = evaluate_script("[document.documentElement.scrollWidth, window.innerWidth]")
    assert_operator width, :<=, viewport, "#{what} is #{width} px wide in a #{viewport} px window"
  end

  test "taking a deposit works at 360 px, and the client sees it" do
    page.current_window.resize_to(360, 800)
    visit new_user_session_path
    sign_in_with_form(@user.email, "password123")
    assert_text "stands."
    visit admin_quote_path(@quote)
    click_on "Take a deposit"
    within("#quote-take-deposit-dialog") do
      assert_fits "the deposit dialog"
      fill_in "Deposit", with: "30"
      click_on "Take a deposit"
    end
    assert_text "started for quote #{@quote.number}"
    deposit = as_business(@business) { Invoice.where(kind: "deposit").order(:id).last }
    assert_equal 1_260_00, deposit.total_cents
    as_business(@business) do
      deposit.mark_sent!(by: @user, channel: "link")
      deposit.record_payment!(by: @user, amount: "1260", received_on: @business.today, payment_method: "check")
    end
    visit admin_quote_path(@quote)
    within("#deposits") { assert_text "Deposit left" }
    assert_fits "the staff quote page"

    visit client_link_path(as_business(@business) { ClientLink.issue!(@quote) }.token)
    within("#quote-progress-deposits") { assert_text "$1,260.00" }
    assert_fits "the client's quote page"
  ensure
    page.current_window.resize_to(1400, 1400) # the browser is shared: later tests expect desktop width
  end
end
