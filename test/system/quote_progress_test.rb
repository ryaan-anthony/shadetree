require "application_system_test_case"

# QTE-09: at 360 px the client's line statuses and totals, and the staff Progress card with its
# "Not going ahead" dialog, fit without scrolling sideways; the dialog marks the work.
class QuoteProgressSystemTest < ApplicationSystemTestCase
  setup do
    @business = businesses(:one)
    @business.update!(auto_create_jobs: false)
    @user = users(:one)
    @quote = as_business(@business) do
      client = Client.create!(display_name: "Maria Lopez", contact_methods_attributes: [ { kind: "email", value: "maria@example.com" } ])
      quote = Quote.start(client:, created_by: @user)
      quote.title = "Garden makeover"
      quote.sync_line_items([ { "key" => "p", "name" => "Planting beds with a fairly long name for a phone", "quantity" => "1", "unit_price" => "600" },
                              { "key" => "l", "name" => "Garden lights", "quantity" => "4", "unit_price" => "75" },
                              { "key" => "g", "name" => "Pergola", "quantity" => "1", "unit_price" => "1800" } ])
      quote.save!
      quote.mark_sent!(by: @user, channel: "link")
      quote.record_response!(:approve, by: @user, signer_name: "Maria Lopez", message: "On site")
      Job.from_quote!(quote.reload, by: @user, picks: { quote.line_items.find_by!(key: "p").id => "1" }).complete!(by: @user)
      Job.from_quote!(quote.reload, by: @user, picks: { quote.line_items.find_by!(key: "l").id => "3" })
      quote.reload
    end
    @link = as_business(@business) { ClientLink.issue!(@quote) }
  end

  def assert_fits(what)
    width, viewport = evaluate_script("[document.documentElement.scrollWidth, window.innerWidth]")
    assert_operator width, :<=, viewport, "#{what} is #{width} px wide in a #{viewport} px window"
  end

  test "the client's progress and the staff dialog work at 360 px" do
    page.current_window.resize_to(360, 800)
    visit client_link_path(@link.token)
    assert_text "Where things stand"
    assert_text "Still expected"
    assert_fits "the client's quote page"

    visit new_user_session_path
    sign_in_with_form(@user.email, "password123")
    assert_text "stands." # Home: signed in (the toast can be gone already)
    visit admin_quote_path(@quote)
    within("#progress-line-g") { click_on "Not going ahead" }
    within("#quote-drop-g") do
      assert_fits "the mark dialog"
      fill_in "Note for the client", with: "You decided to wait until spring"
      click_on "Mark not going ahead"
    end
    assert_text "Pergola: marked not going ahead"
    within("#progress-line-g") { assert_text "You decided to wait until spring" }
    assert_fits "the staff quote page"
    assert_equal 1, as_business(@business) { @quote.line_items.find_by!(key: "g").not_going_ahead_quantity }
  ensure
    page.current_window.resize_to(1400, 1400) # the browser is shared: later tests expect desktop width
  end
end
