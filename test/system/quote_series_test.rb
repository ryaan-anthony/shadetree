require "application_system_test_case"

# JOB-10: at 360 px the builder's Repeat card (ticking it shows its fields), the staff Visits card
# with its Stop dialog, and the client's schedule fit without scrolling sideways.
class QuoteSeriesSystemTest < ApplicationSystemTestCase
  setup do
    @business = businesses(:one)
    @user = users(:one)
    @draft, @quote = as_business(@business) do
      client = Client.create!(display_name: "Maria Lopez", contact_methods_attributes: [ { kind: "email", value: "maria@example.com" } ],
                              properties_attributes: [ { address_line1: "12 Elm St", billing: true } ])
      draft = Quote.start(client:, created_by: @user)
      draft.update!(title: "Weekly mowing")
      quote = Quote.start(client:, created_by: @user)
      quote.title = "Monthly lawn treatment with a fairly long name for a phone"
      quote.sync_line_items([ { "key" => "f", "name" => "Fertilize and weed control", "quantity" => "1", "unit_price" => "85" } ])
      quote.build_series(frequency: "monthly", starts_on: @business.today + 3, ends: "count", occurrences_count: 6, timing: "window", start_time: "08:00", window_end_time: "10:00")
      quote.save!
      quote.mark_sent!(by: @user, channel: "link")
      quote.record_response!(:approve, by: @user, signer_name: "Maria Lopez", message: "Phone")
      [ draft, quote.reload ]
    end
    @link = as_business(@business) { ClientLink.issue!(@quote) }
  end

  def assert_fits(what)
    width, viewport = evaluate_script("[document.documentElement.scrollWidth, window.innerWidth]")
    assert_operator width, :<=, viewport, "#{what} is #{width} px wide in a #{viewport} px window"
  end

  test "the Repeat card, the Visits card and the client's schedule work at 360 px" do
    page.current_window.resize_to(360, 800)
    visit client_link_path(@link.token)
    assert_text "Your schedule"
    assert_text "Still expected"
    assert_fits "the client's schedule"

    visit new_user_session_path
    sign_in_with_form(@user.email, "password123")
    assert_text "stands."
    visit edit_admin_quote_path(@draft)
    assert_no_selector "#quote-repeat-fields", visible: true
    check "Repeat this work"
    assert_selector "#quote-repeat-fields", visible: true
    choose "Monthly"
    fill_in "First visit", with: @business.today + 7
    find("#quote_series_starts_on").send_keys(:tab)
    assert_fits "the builder's Repeat card"
    within("#quote-repeat-summary") { assert_text "Monthly from" }
    assert as_business(@business) { @draft.reload.recurring? }, "autosaved"

    visit admin_quote_path(@quote)
    within("#series") { assert_text "Booked" }
    assert_fits "the staff quote page"
    click_on "Stop visits"
    within("#series-stop") do
      assert_fits "the stop dialog"
      click_on "Stop visits"
    end
    assert_text "Visits stopped"
    assert as_business(@business) { @quote.series.reload.stopped? }
  ensure
    page.current_window.resize_to(1400, 1400) # the browser is shared: later tests expect desktop width
  end
end
