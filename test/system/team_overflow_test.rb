require "application_system_test_case"

# The Team page's Members table fits its column beside "Invite someone" at 1280 px with the menu
# open (about 640 px): with a role picker and Save on every row it used to scroll sideways, more
# so with a long name or email. Below 1280 px "Invite someone" moves under the lists (owner,
# 2026-12-01), so 1024 and 1100 px with the menu open fit too. Collapsed, at 1440 px and on a
# phone it fits as well. A second location adds a "Works at" line under each role.
class TeamOverflowTest < ApplicationSystemTestCase
  setup do
    @business = businesses(:one)
    @business.update!(plan_overrides: { "features" => { "locations" => true } })
    as_business(@business) do
      { "dispatch@example.com" => [ "Dee", "Morgan", nil ], "tech@example.com" => [ "Marcus", "Reyes", "Lead technician" ],
        "admin@example.com" => [ "Priya", "Shah", "Office manager" ],
        "bartholomew.featherstonehaugh-montgomery@verylongcompanyname-landscaping.example.com" => [ "Bartholomew Alexander", "Featherstonehaugh-Montgomery", "Senior crew lead, irrigation" ],
        "christopherjonathanmaximilianwashington@nohyphenslandscapingservices.example.com" => [ "Maximilianchristopher", "Wolfeschlegelsteinhausenbergerdorff", nil ],
        "jennifer.hernandez-garcia@gmail.com" => [ "Jennifer", "Hernandez-Garcia", "Office manager" ] }
        .each_with_index do |(email, (first_name, last_name, title)), i|
          user = User.create!(email:, first_name:, last_name:, password: "password123", confirmed_at: Time.current)
          BusinessUser.create!(business: @business, user:, role: i.even? ? "technician" : "admin", title:)
        end
      yards = [ "North yard and irrigation depot", "Riverside commercial branch", "Westgate" ].map { Location.create!(name: _1) }
      @business.business_users.each_with_index do |member, i|
        yards.first(i % 4).each { LocationMember.create!(location: _1, user_id: member.user_id) }
      end
    end
    visit new_user_session_path
    sign_in_with_form(users(:one).email, "password123")
    assert_text "Home"
  end

  test "the Members table doesn't scroll sideways at 1280 px, with the menu open or collapsed" do
    resize_window(1280, 900)
    visit admin_team_path
    assert_selector "#main tbody select", count: 6 # a role picker and Save on every row but yours
    assert_selector "#main .members-table td", text: "Works at: North yard and irrigation depot, Riverside commercial branch, and Westgate"
    assert_members_table_fits "1280 px, menu open"
    assert_email_whole "1280 px, menu open"
    assert_invite_beside_members true, "1280 px"

    click_on "Collapse menu"
    assert_selector ".shell[data-collapsed='true']"
    assert_members_table_fits "1280 px, menu collapsed"
    click_on "Open navigation"
    assert_no_selector ".shell[data-collapsed]"

    resize_window(1440, 900)
    assert_members_table_fits "1440 px"
    [ 1100, 1024 ].each do |width|
      resize_window(width, 900)
      assert_no_selector ".shell[data-collapsed]" # the menu is open
      assert_members_table_fits "#{width} px, menu open"
      assert_invite_beside_members false, "#{width} px"
    end
    resize_window(390, 844)
    assert_members_table_fits "390 px"
    assert_email_whole "390 px", one_line: true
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

  # "Invite someone" beside the lists (its top level with Members), or under them.
  def assert_invite_beside_members(beside, where)
    members_top, members_bottom, invite_top = evaluate_script(<<~JS)
      (() => { const m = document.querySelector("#main .members-table").closest(".card").getBoundingClientRect();
        const i = document.querySelector("#invite-someone").getBoundingClientRect();
        return [m.top, m.bottom, i.top] })()
    JS
    if beside
      assert_in_delta members_top, invite_top, 1, "At #{where} Invite someone sits beside Members"
    else
      assert_operator invite_top, :>, members_bottom, "At #{where} Invite someone sits under Members"
    end
  end

  # #462: an address is never broken mid-part: before the @ and from it each stay whole, and the
  # whole of it is in view. On a phone an everyday address keeps to one line; in the 640px
  # Members column at 1280 it may break before the @.
  def assert_email_whole(where, email = "jennifer.hernandez-garcia@gmail.com", one_line: false)
    lines, tops, inside = evaluate_script(<<~JS)
      (() => { const e = [...document.querySelectorAll("#main .email-whole")].find((n) => n.textContent === #{email.to_json});
        const r = e.getBoundingClientRect(), cell = e.closest("td").getBoundingClientRect();
        const parts = [...e.querySelectorAll("span")], line = parseFloat(getComputedStyle(e).lineHeight);
        return [parts.map((part) => part.getBoundingClientRect().height < line * 1.5 ? 1 : 2),
                parts.map((part) => Math.round(part.getBoundingClientRect().top)),
                r.left >= cell.left - 1 && r.right <= cell.right + 1 && r.right <= document.documentElement.clientWidth] })()
    JS
    assert_equal [ 1, 1 ], lines, "At #{where} part of #{email} breaks over lines"
    assert_equal 1, tops.uniq.size, "At #{where} #{email} breaks before the @" if one_line
    assert inside, "At #{where} #{email} isn't fully in view"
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
