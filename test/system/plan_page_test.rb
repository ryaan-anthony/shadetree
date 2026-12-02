require "application_system_test_case"

# BIL-01 (owner, 2026-12-01): on the plan page Compare plans is the main block, each plan's
# button heading its column. On a phone the row labels are a narrow column that stays on the
# left, so the plans' buttons are on screen or a short sideways scroll away.
class PlanPageTest < ApplicationSystemTestCase
  setup do
    Billing::PlanSync.new.run!
    visit new_user_session_path
    sign_in_with_form(users(:one).email, "password123")
    assert_text "Home"
  end

  test "at 390 px the choose buttons are a short scroll away at most, and the labels stay put" do
    resize_window(390, 844)
    visit admin_plan_path
    assert_selector "#choose-starter button", text: "Choose Starter"
    assert_eventually(-> { "the fonts loaded" }) { evaluate_script("document.fonts.status") == "loaded" }
    assert_operator scroll_needed("#choose-starter button"), :<=, 0, "Choose Starter is on screen without scrolling"
    assert_operator scroll_needed("#choose-business button"), :<=, 160, "Choose Business is a short scroll away"
    doc, viewport = evaluate_script("[document.documentElement.scrollWidth, document.documentElement.clientWidth]")
    assert_operator doc, :<=, viewport, "the page itself doesn't scroll sideways"

    execute_script("document.querySelector('[aria-label=\"Compare plans\"]').scrollLeft = 10000")
    label_left, region_left = evaluate_script(<<~JS)
      (() => [document.querySelector("#feature-sms th").getBoundingClientRect().left,
              document.querySelector('[aria-label="Compare plans"]').getBoundingClientRect().left])()
    JS
    assert_in_delta region_left, label_left, 2, "the row labels stay on the left while the plans scroll"
  ensure
    page.current_window.resize_to(1400, 1400) # the browser is shared: later tests expect desktop width
  end

  private

  # How far the Compare plans region must scroll sideways to show the whole element.
  def scroll_needed(selector)
    evaluate_script(<<~JS)
      (() => { const r = document.querySelector('[aria-label="Compare plans"]').getBoundingClientRect();
        const b = document.querySelector(#{selector.to_json}).getBoundingClientRect();
        return Math.ceil(b.right - r.right) })()
    JS
  end

  def assert_eventually(message)
    page.document.synchronize { yield || raise(Capybara::ExpectationNotMet, message.call) }
  rescue Capybara::ExpectationNotMet => e
    flunk e.message
  end

  def resize_window(width, height)
    page.driver.browser.manage.window.resize_to(width, height)
    assert_eventually(-> { "the window is #{width} wide" }) { evaluate_script("innerWidth") == width }
  end
end
