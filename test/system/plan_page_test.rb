require "application_system_test_case"

# BIL-01, laid out as docs/mockups/app/plan-redesign.html (owner, 2026-12-14): the status card's
# one button is the next step and on screen without scrolling, even on a phone; the plans are
# cards that never make the page scroll sideways; the full comparison is collapsed, opens from a
# link to it, and on a phone keeps its row labels on the left while the plans scroll.
class PlanPageTest < ApplicationSystemTestCase
  setup do
    Billing::PlanSync.new.run!
    visit new_user_session_path
    sign_in_with_form(users(:one).email, "password123")
    assert_text "Home"
  end

  test "at 390 px the next step is on screen, the cards fit, and the comparison keeps its labels" do
    resize_window(390, 844)
    visit admin_plan_path
    assert_selector "#upgrade-recommended", text: "Upgrade to Pro"
    assert_selector "#choose-pro button", text: "Choose Pro"
    assert_eventually(-> { "the fonts loaded" }) { evaluate_script("document.fonts.status") == "loaded" }
    bottom, height = evaluate_script("[document.querySelector('#upgrade-recommended').getBoundingClientRect().bottom, innerHeight]")
    assert_operator bottom, :<=, height, "Upgrade to Pro is on screen without scrolling"
    first_card = evaluate_script("[...document.querySelectorAll('#choose-plan > div')].sort((a, b) => a.getBoundingClientRect().top - b.getBoundingClientRect().top)[0].id")
    assert_equal "choose-pro", first_card, "on a phone the recommended plan's card comes first"
    doc, viewport = evaluate_script("[document.documentElement.scrollWidth, document.documentElement.clientWidth]")
    assert_operator doc, :<=, viewport, "the page itself doesn't scroll sideways"

    assert_no_selector "#compare-plans"
    find("#compare-details summary").click
    assert_selector "#compare-plans"
    execute_script("document.querySelector('[aria-label=\"Compare plans\"]').scrollLeft = 10000")
    label_left, region_left = evaluate_script(<<~JS)
      (() => [document.querySelector("#feature-sms th").getBoundingClientRect().left,
              document.querySelector('[aria-label="Compare plans"]').getBoundingClientRect().left])()
    JS
    assert_in_delta region_left, label_left, 2, "the row labels stay on the left while the plans scroll"
  ensure
    page.current_window.resize_to(1400, 1400) # the browser is shared: later tests expect desktop width
  end

  test "a link to the comparison (the trial banner's See plans, emails) opens it" do
    visit admin_plan_path(anchor: "compare-plans")
    assert_selector "details#compare-details[open]"
    assert_selector "#compare-plans", visible: true
  end

  private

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
