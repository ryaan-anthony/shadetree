require "application_system_test_case"

# PLT-26: icon-only controls show their name on hover and on keyboard focus: the top bar's Help
# and Notifications, and a builder line's Move up, Move down and Remove. The hint stays inside
# the window on a phone and goes on Escape.
class TooltipsTest < ApplicationSystemTestCase
  setup do
    @business = businesses(:one)
    @quote = as_business(@business) do
      client = Client.create!(display_name: "Maria Lopez", contact_methods_attributes: [ { kind: "email", value: "maria@example.com" } ])
      Quote.start(client:).tap do |quote|
        quote.sync_line_items([ { "key" => "k1", "name" => "Spraying", "quantity" => "1", "unit_price" => "80" },
                                { "key" => "k2", "name" => "Pruning", "quantity" => "1", "unit_price" => "60" } ])
        quote.save!
      end
    end
    visit new_user_session_path
    sign_in_with_form(users(:one).email, "password123")
    assert_text "Home"
    visit admin_root_path # waits for the page's scripts and input: a hover before they listen is missed
  end

  def tooltip = find(".tooltip:popover-open")
  def assert_no_tooltip = assert_no_selector(".tooltip:popover-open", visible: :all)

  test "the top bar's icons name themselves on hover and on keyboard focus" do
    find("#help-menu").hover
    assert_equal "Help", tooltip.text
    find("body").send_keys(:escape)
    assert_no_tooltip

    execute_script("document.getElementById('help-menu').focus()")
    find("#help-menu").send_keys(:tab) # the next stop: Notifications, by keyboard
    assert_equal "Notifications", tooltip.text
    find("#help-menu").click # a press hides it, so the menu isn't covered
    assert_no_tooltip
  end

  test "an open menu's button doesn't show its hint over the menu" do
    find("#help-menu").click
    assert_selector "#help-menu[aria-expanded=true]"
    find("#help-menu svg").hover
    sleep 0.5 # past the hover delay
    assert_no_tooltip
    find("#help-menu").click # closes the menu
    assert_selector "#help-menu[aria-expanded=false]"
    find(".topbar a[href='#{admin_notifications_path}']").hover
    find("#help-menu").hover
    assert_equal "Help", tooltip.text
  end

  test "the hint shows above an open dialog" do
    visit edit_admin_quote_path(@quote)
    click_on "New client"
    assert_selector "dialog[open] input:focus" # its form has loaded and taken focus (a scroll in it hides a hint)
    close = find("dialog[open] button[aria-label=Close]")
    close.hover
    assert_equal "Close", tooltip.text
    on_top = tooltip.evaluate_script(<<~JS)
      (() => { const box = this.getBoundingClientRect(); return document.elementFromPoint(box.left + box.width / 2, box.top + box.height / 2) === this })()
    JS
    assert on_top, "the hint is under the dialog"
  end

  test "a builder line's move and remove buttons name themselves" do
    visit edit_admin_quote_path(@quote)
    line = all("[data-quote-builder-target=line]", minimum: 2).last
    [ "Move up", "Move down", "Remove this line" ].each do |name|
      line.find("button[aria-label='#{name}']").hover
      assert_equal name, tooltip.text
    end
  end

  test "on a 360 px phone the hint stays inside the window" do
    page.current_window.resize_to(360, 740)
    visit admin_clients_path
    find(".topbar a[href='#{admin_notifications_path}']").hover
    box = tooltip.evaluate_script("this.getBoundingClientRect().toJSON()")
    assert_operator box["left"], :>=, 0
    assert_operator box["right"], :<=, evaluate_script("document.documentElement.clientWidth") # 360, or the narrowest a local Chrome allows
  ensure
    page.current_window.resize_to(1400, 1400)
  end
end
