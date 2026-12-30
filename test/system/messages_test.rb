require "application_system_test_case"

# NTF-08 in a browser: a conversation on a phone and a wide screen, with an axe check, new texts
# showing by themselves, and the count of what's being typed.
class MessagesTest < ApplicationSystemTestCase
  AXE = Pathname(Gem.loaded_specs.fetch("axe-core-api").full_gem_path).join("node_modules/axe-core/axe.min.js")

  setup do
    @business = businesses(:one)
    allow_texts!(@business)
    @client = texting_client(@business)
    texted!(@business, at: 1.hour.ago)
    IncomingText.receive(sender: "2155550100", body: "Running 15 min late")
    visit new_user_session_path
    sign_in_with_form(users(:one).email, "password123")
    assert_text "Home"
  end

  teardown { page.current_window.resize_to(1400, 1400) } # the size every system test expects

  def assert_axe_clean(label)
    execute_script(AXE.read) unless evaluate_script("typeof window.axe === 'object'")
    problems = evaluate_async_script(<<~JS)
      const done = arguments[0]
      axe.run(document, { runOnly: { type: "tag", values: ["wcag2a", "wcag2aa", "wcag21a", "wcag21aa", "best-practice"] } })
        .then((r) => done(r.violations.map((v) => `${v.id} (${v.help}): ${v.nodes.slice(0, 3).map((n) => n.target.join(" ")).join(" | ")}`)))
    JS
    assert_empty problems, "axe on #{label}:\n#{problems.join("\n")}"
  end

  test "reading and writing, on a phone and a wide screen" do
    with_text_gateway do
      [ [ 360, 740 ], [ 1280, 800 ] ].each do |size|
        page.current_window.resize_to(*size)
        visit admin_conversations_path
        assert_axe_clean "the list at #{size.first}"
        click_link @client.display_name
        assert_selector "#text-thread .text-in", text: "Running 15 min late"
        assert_axe_clean "a conversation at #{size.first}"
        assert_equal evaluate_script("document.documentElement.clientWidth"), evaluate_script("document.documentElement.scrollWidth"), "no sideways scroll"
      end
      fill_in "text-body", with: "x" * 150
      assert_text "10 left in this text"
      fill_in "text-body", with: "x" * 161
      assert_text "161 characters, sent as 2 texts"
      fill_in "text-body", with: "See you soon 👍"
      assert_no_text "sent as"
      click_button "Send"
      assert_selector "#text-thread .text-out", text: "See you soon"
      IncomingText.receive(sender: "2155550100", body: "Great, thanks")
      assert_selector "#text-thread .text-in", text: "Great, thanks", wait: 15
    end
  end
end
