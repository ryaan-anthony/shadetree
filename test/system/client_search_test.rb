require "application_system_test_case"

# CLI-02 in a browser: search as you type, the archived tab, and the client picker with its
# quick-create handshake.
class ClientSearchSystemTest < ApplicationSystemTestCase
  setup do
    @business = businesses(:one)
    as_business(@business) do
      [ [ "Maria Lopez", "(555) 010-0100" ], [ "Sam Okafor", "555-010-0299" ] ].each do |name, phone|
        Client.create!(display_name: name, contact_methods_attributes: [ { kind: "phone", value: phone } ])
      end
      Client.create!(display_name: "Old Okafor", contact_methods_attributes: [ { kind: "phone", value: "555-010-0300" } ]).archive!
    end
    visit new_user_session_path
    sign_in_with_form(users(:one).email, "password123")
    assert_text "Home"
  end

  # Types into the search box until the results show it took. On a slow headless Chrome,
  # keys can be lost (the box stays empty and the list never filters); typing again is safe,
  # since only the last search counts. A real failure still fails, after 15 seconds.
  # The results must be this search's own (their summary names it): the list left by the last
  # search can already show and hide the same names while this one is still on its way.
  # Waits for the summary line naming this search, so it only suits searches that find
  # something; one that finds nothing shows the empty state instead and would time out here.
  def search_clients(text, shows:, hides: nil)
    field = find_field("Search clients")
    summary = /matching #{Regexp.escape(text)}\z/
    page.document.synchronize(15) do
      field.fill_in(with: text) unless field.value == text
      done = field.value == text && page.has_selector?("#client_results [data-results-summary]", text: summary, visible: :all, wait: 3) &&
             (hides.nil? || page.has_no_text?(hides, wait: 0)) && page.has_text?(shows, wait: 0)
      raise Capybara::ExpectationNotMet, "searching for #{text.inspect} didn't filter the list (the box holds #{field.value.inspect})" unless done
    end
  end

  test "typing filters the list in place, and the archived tab keeps working with search" do
    visit admin_clients_path
    search_clients "+1 555 010 0299", shows: "Sam Okafor", hides: "Maria Lopez"
    assert_current_path admin_clients_path # search terms never go into the URL

    search_clients "okafor", shows: "Sam Okafor", hides: "Maria Lopez"
    find("label.tab-radio", text: "Archived").click
    assert_text "Old Okafor"
    assert_no_text "Sam Okafor"

    search_clients "old", shows: "Old Okafor"
    assert find("input[name=archived][value='1']", visible: :all).checked?
  end

  # The tab used to be inside the results frame, so a result landing between pressing the tab
  # and letting go replaced it, and the click was lost (seen on CI: still the active list).
  test "a search result arriving while the archived tab is pressed doesn't lose the press" do
    visit admin_clients_path
    search_clients "okafor", shows: "Sam Okafor", hides: "Maria Lopez"
    tab = find("label.tab-radio", text: "Archived")
    page.driver.browser.action.move_to(tab.native).click_and_hold.perform
    # A result arrives while the button is down (as a slow search answering late would).
    execute_script(<<~JS)
      document.querySelector("#client_results [data-results-summary]").dataset.old = ""
      document.getElementById("client-filters").requestSubmit()
    JS
    assert_no_selector "#client_results [data-results-summary][data-old]", visible: :all
    page.driver.browser.action.release.perform
    assert_text "Old Okafor"
    assert_no_text "Sam Okafor"
    assert find("input[name=archived][value='1']", visible: :all).checked?
  end

  test "the picker finds a client by keyboard, refuses an empty submit, and takes a new client" do
    visit styleguide_path(anchor: "pickers")
    within("#picker-demo") do
      input = find("input[type=search]")
      # The blocked submit shows the browser's validation bubble and moves focus. On a slow CI
      # Chrome the click can be lost (no message appears), so submit again until it shows;
      # typing that races the bubble can be lost too, so wait for it before typing.
      message = -> { evaluate_script("arguments[0].validationMessage", input) }
      page.document.synchronize(15) do
        click_on "Submit" if message.call.empty?
        raise Capybara::ExpectationNotMet, "no validation message yet" if message.call.empty?
      end
      assert_equal "Choose a client, or add a new one.", message.call
    end
    assert_nil find("#picker-demo")["data-submitted"], "an empty required picker blocks the submit"
    within("#picker-demo") do
      input = find("input[type=search]")
      input.click
      # #495: opening it lists recent clients (active ones only), most recent first.
      group = find("[role=listbox] [role=group]", text: "Recent clients")
      assert_equal "Recent clients", find_by_id(group["aria-labelledby"]).text
      assert_equal [ "Sam Okafor", "Maria Lopez" ], all("[role=option] span.font-semibold").map(&:text).first(2)
      assert_no_selector "[role=option]", text: "Old Okafor"
      input.fill_in(with: "maria")
      assert_equal "maria", input.value
      assert_selector "[role=option]", text: "Maria Lopez"
      assert_no_selector "[role=option]", text: "Sam Okafor" # this search's results, not the recent list
      find("input[type=search]").send_keys(:down, :enter)
      assert_text "Maria Lopez"
      maria = as_business(@business) { Client.find_by!(display_name: "Maria Lopez") }
      assert_equal maria.uid, find("input[type=hidden][name='demo[client]']", visible: :all).value

      click_on "Change"
      click_on "New client"
    end
    within("dialog[open]") do
      fill_in "Name", with: "Picker Person"
      find("input[type=tel]").fill_in(with: "555-777-1234")
      click_on "Add client"
    end
    assert_no_selector "dialog[open]"
    within("#picker-demo") { assert_text "Picker Person" }
    person = as_business(@business) { Client.find_by!(display_name: "Picker Person") }
    assert_equal person.uid, find("input[type=hidden][name='demo[client]']", visible: :all).value
  end

  test "a picker search that races a focus change still finishes" do
    visit styleguide_path(anchor: "pickers")
    within("#picker-demo") do
      input = find("input[type=search]")
      input.fill_in(with: "sam")
      assert_equal "sam", input.value # the typing arrived (it didn't, on CI, when keys weren't delivered)
      # Focus leaves before the debounced search fires; it used to be dropped here.
      execute_script("arguments[0].blur()", input)
      assert_no_selector "[role=option]"
      # The search finished while the list was hidden.
      assert_selector "[data-client-picker-target=status]", text: "1 clients", visible: :all, wait: 5
      input.click
      assert_selector "[role=option]", text: "Sam Okafor"
    end
  end
end
