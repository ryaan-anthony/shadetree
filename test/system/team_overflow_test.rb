require "application_system_test_case"

# The Team page's Members table fits its column beside "Invite someone" at 1280 px with the menu
# open (about 640 px): with a role picker and Save on every row it used to scroll sideways, more
# so with a long name or email. Collapsed, at 1440 px and on a phone it fits as well.
class TeamOverflowTest < ApplicationSystemTestCase
  setup do
    @business = businesses(:one)
    as_business(@business) do
      { "dispatch@example.com" => [ "Dee", "Morgan", nil ], "tech@example.com" => [ "Marcus", "Reyes", "Lead technician" ],
        "admin@example.com" => [ "Priya", "Shah", "Office manager" ],
        "bartholomew.featherstonehaugh-montgomery@verylongcompanyname-landscaping.example.com" => [ "Bartholomew Alexander", "Featherstonehaugh-Montgomery", "Senior crew lead, irrigation" ],
        "christopherjonathanmaximilianwashington@nohyphenslandscapingservices.example.com" => [ "Maximilianchristopher", "Wolfeschlegelsteinhausenbergerdorff", nil ] }
        .each_with_index do |(email, (first_name, last_name, title)), i|
          user = User.create!(email:, first_name:, last_name:, password: "password123", confirmed_at: Time.current)
          BusinessUser.create!(business: @business, user:, role: i.even? ? "technician" : "admin", title:)
        end
    end
    visit new_user_session_path
    sign_in_with_form(users(:one).email, "password123")
    assert_text "Home"
  end

  test "the Members table doesn't scroll sideways at 1280 px, with the menu open or collapsed" do
    resize_window(1280, 900)
    visit admin_team_path
    assert_selector "#main tbody select", count: 5 # a role picker and Save on every row but yours
    assert_members_table_fits "1280 px, menu open"

    click_on "Collapse menu"
    assert_selector ".shell[data-collapsed='true']"
    assert_members_table_fits "1280 px, menu collapsed"
    click_on "Open navigation"
    assert_no_selector ".shell[data-collapsed]"

    resize_window(1440, 900)
    assert_members_table_fits "1440 px"
    resize_window(390, 844)
    assert_members_table_fits "390 px"
  ensure
    page.current_window.resize_to(1400, 1400) # the browser is shared: later tests expect desktop width
  end

  private

  # Retries the block (Capybara's wait time) until it's truthy.
  def assert_eventually(message)
    page.document.synchronize { yield || raise(Capybara::ExpectationNotMet, message.call) }
  rescue Capybara::ExpectationNotMet => e
    flunk e.message
  end

  # Waits for the resize to land, so a measurement never comes from the old width.
  def resize_window(width, height)
    page.driver.browser.manage.window.resize_to(width, height)
    assert_eventually(-> { "the window is #{width} wide" }) { evaluate_script("innerWidth") == width }
  end

  def assert_members_table_fits(where)
    assert_text "Featherstonehaugh"
    # The web fonts set the columns' widths; measure once they're in.
    assert_eventually(-> { "the fonts loaded" }) { evaluate_script("document.fonts.status") == "loaded" }
    wrap, table, doc, viewport = evaluate_script(<<~JS)
      (() => { const w = document.querySelector("#main .table-wrap");
        return [w.clientWidth, w.scrollWidth, document.documentElement.scrollWidth, document.documentElement.clientWidth] })()
    JS
    assert_operator table, :<=, wrap, "At #{where} the Members table is #{table} px wide in a #{wrap} px card"
    assert_operator doc, :<=, viewport, "At #{where} the page is #{doc} px wide in a #{viewport} px window"
  end
end
