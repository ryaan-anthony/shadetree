require "application_system_test_case"

# NTF-09: texting a quote from a phone-sized screen.
class PhoneTextsSystemTest < ApplicationSystemTestCase
  teardown { page.current_window.resize_to(1400, 1400) } # the window is shared with the tests after it

  test "the text is ready, and the page fits a phone" do
    businesses(:one).update!(email: "office@example.com")
    quote = Tenancy.with_business(businesses(:one)) do
      client = Client.create!(display_name: "Maria Lopez", contact_methods_attributes: [ { kind: "phone", value: "5125550100" } ])
      Quote.start(client:).tap do |new_quote|
        new_quote.sync_line_items([ { "key" => "a", "name" => "Cleanup", "quantity" => "1", "unit_price" => "200", "taxable" => "0" } ])
        new_quote.save!
      end
    end
    visit new_user_session_path
    sign_in_with_form(users(:one).email)
    assert_text "Home"
    page.current_window.resize_to(360, 740)
    visit new_admin_quote_send_path(quote)
    click_on "Text it"
    assert_text "Ready to text"
    assert_operator evaluate_script("document.documentElement.scrollWidth"), :<=, 360
  end

  test "Texts to send fits a phone, before and after opening one" do
    business = businesses(:one)
    Tenancy.with_business(business) do
      client = Client.create!(display_name: "Maria Lopez", contact_methods_attributes: [ { kind: "phone", value: "5125550100" } ])
      Job.create!(client:, title: "Spring cleanup and mulch").visits.new(scheduled_on: business.today + 1, timing: "anytime").schedule!(by: users(:one), notify_client: false)
    end
    visit new_user_session_path
    sign_in_with_form(users(:one).email)
    assert_text "Home"
    page.current_window.resize_to(360, 740)
    visit admin_texts_to_send_path
    click_on "Text Maria Lopez"
    assert_text "Ready to text"
    assert_text "Opened today"
    assert_operator evaluate_script("document.documentElement.scrollWidth"), :<=, 360
  end
end
