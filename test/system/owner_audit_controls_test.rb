require "application_system_test_case"

# PLT-26: things that stay in view and explain themselves. The builder's Totals stops below the
# top bar, a line's Description says it opens and whether it's written, the Send page's message
# box grows with its text, and the Clients list's Sort by lines up with the search box.
class OwnerAuditControlsTest < ApplicationSystemTestCase
  setup do
    @business = businesses(:one)
    @quote = as_business(@business) do
      client = Client.create!(display_name: "Maria Lopez", tags: [ "hedges" ], contact_methods_attributes: [ { kind: "email", value: "maria@example.com" } ])
      Quote.start(client:).tap do |quote|
        quote.sync_line_items((1..8).map { |n| { "key" => "k#{n}", "name" => "Item #{n}", "quantity" => "1", "unit_price" => "10" } })
        quote.save!
      end
    end
    visit new_user_session_path
    sign_in_with_form(users(:one).email, "password123")
    assert_text "Home"
  end

  def top_of(selector) = evaluate_script("document.querySelector(#{selector.to_json}).getBoundingClientRect().top")
  def bottom_of(selector) = evaluate_script("document.querySelector(#{selector.to_json}).getBoundingClientRect().bottom")

  test "scrolled, the builder's Totals card stays below the top bar at 1280" do
    page.current_window.resize_to(1280, 800)
    visit edit_admin_quote_path(@quote)
    assert_selector "aside.sticky-aside", text: "Totals"
    execute_script("window.scrollTo(0, document.body.scrollHeight)")
    assert_operator evaluate_script("window.scrollY"), :>, 0, "the page scrolls"
    assert_operator top_of("aside.sticky-aside"), :>=, bottom_of(".topbar"), "the Totals card slides under the top bar"
  ensure
    page.current_window.resize_to(1400, 1400)
  end

  test "a line's Description says it opens, and whether it's written" do
    visit edit_admin_quote_path(@quote)
    line = first("[data-quote-builder-target=line]")
    toggle = line.find("summary", text: "Add a description")
    assert toggle.has_css?("svg"), "a marker shows it opens"
    toggle.click
    line.fill_in "Description", with: "   "
    assert line.has_css?("summary", text: "Add a description"), "spaces alone aren't a description"
    line.fill_in "Description", with: "Two passes, front and back"
    assert line.has_css?("summary", text: "Description · added")
    assert line.has_no_css?("summary", text: "Add a description")
  end

  test "the Send page's message box grows with its text at 1280 and on a phone" do
    message = Array.new(14) { |n| "Line #{n + 1} of a long note about the work, so it wraps on a phone." }.join("\n")
    [ [ 1280, 900 ], [ 360, 740 ] ].each do |width, height|
      page.current_window.resize_to(width, height)
      visit new_admin_quote_send_path(@quote)
      box = find_field("Message")
      box.fill_in(with: message)
      assert_operator box.evaluate_script("this.scrollHeight - this.clientHeight"), :<=, 1, "At #{width} px the message's last line is cut off"
    end
  ensure
    page.current_window.resize_to(1400, 1400)
  end

  test "typing in a grown message box keeps the page where it is" do
    page.current_window.resize_to(360, 700)
    visit new_admin_quote_send_path(@quote)
    box = find_field("Message")
    box.fill_in(with: Array.new(40) { |n| "Line #{n + 1}" }.join("\n"))
    execute_script("window.scrollTo(0, document.documentElement.scrollHeight)")
    before = evaluate_script("window.scrollY")
    assert_operator before, :>, 0, "the page scrolls"
    box.execute_script("this.dispatchEvent(new Event('input', { bubbles: true }))")
    assert_equal before, evaluate_script("window.scrollY"), "the page jumped while the box was measured"
  ensure
    page.current_window.resize_to(1400, 1400)
  end

  test "the message box grows when Start from fills it in" do
    as_business(@business) { MessageTemplate.create!(name: "Long note", subject: "Your quote", body: Array.new(16) { |n| "Paragraph #{n + 1} of the note." }.join("\n")) }
    visit new_admin_quote_send_path(@quote)
    select "Long note", from: "Start from"
    box = find_field("Message", with: /Paragraph 16/)
    assert_operator box.evaluate_script("this.scrollHeight - this.clientHeight"), :<=, 1, "the filled-in message is cut off"
  end

  test "on the Clients list, Tag and Sort by line up with the search box" do
    page.current_window.resize_to(1280, 800)
    visit admin_clients_path
    %w[#tag #sort].each do |select|
      assert_in_delta top_of("#q"), top_of(select), 1, "#{select} isn't level with the search box"
      assert_in_delta bottom_of("#q"), bottom_of(select), 1, "#{select} isn't level with the search box"
    end
  ensure
    page.current_window.resize_to(1400, 1400)
  end
end
