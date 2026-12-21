require "application_system_test_case"

# QTE-10: at 360 px the change builder (its autosave and summary) and the client's approval fit
# without scrolling sideways, and the client approves a change from their phone.
class ChangeOrdersSystemTest < ApplicationSystemTestCase
  setup do
    @business = businesses(:one)
    @business.update!(auto_create_jobs: false, quote_expiry_days: 30)
    @user = users(:one)
    @quote = as_business(@business) do
      client = Client.create!(display_name: "Maria Lopez", contact_methods_attributes: [ { kind: "email", value: "maria@example.com" } ])
      quote = Quote.start(client:, created_by: @user)
      quote.title = "Backyard trees"
      quote.sync_line_items([ { "key" => "t", "name" => "Tree removal with a fairly long name for a phone", "quantity" => "10", "unit_price" => "120" },
                              { "key" => "g", "name" => "Gutter cleaning", "quantity" => "1", "unit_price" => "165" } ])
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

  test "staff change the quote and the client approves it, at 360 px" do
    page.current_window.resize_to(360, 800)
    visit new_user_session_path
    sign_in_with_form(@user.email, "password123")
    assert_text "stands."
    visit admin_quote_path(@quote)
    click_on "Change quote"
    assert_text "Change quote #{@quote.number}"
    fill_in "line-qty-t", with: "12"
    within("#change-order-what") { assert_text "10 to 12" }
    assert_fits "the change builder"
    within("#builder-bar") { click_on "Send to client" } # PLT-28: on a phone, in the bar with the total
    assert_text "Send change order"
    assert_fits "the send page"
    click_on "Get the link"
    # Its toast goes after 10 seconds, which a slow run can outlast: the link to copy is what stays.
    assert_button "Copy link"
    link = as_business(@business) { @quote.reload.client_link! }

    Capybara.reset_sessions!
    page.current_window.resize_to(360, 800)
    visit client_link_path(link.token)
    within("#change-order") { assert_text "Tree removal" }
    assert_fits "the client's change"
    click_on "Approve change"
    within("#change-order-approve") do
      assert_fits "the approve dialog"
      fill_in "Type your full name to sign", with: "Maria Lopez"
      check "change_order_terms"
      click_on "Approve change"
    end
    assert_text "is approved and your quote is updated"
    within("#quote-changes") { assert_text "approved by Maria Lopez" }
    assert_equal 12, as_business(@business) { @quote.line_items.find_by!(key: "t").quantity.to_i }
  ensure
    page.current_window.resize_to(1400, 1400) # the browser is shared: later tests expect desktop width
  end
end
