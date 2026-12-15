require "application_system_test_case"

# BIL-01, round 2 (owner, 2026-12-14; docs/mockups/app/plan-v2.html): the plans and their buttons
# are on the first screen, on a laptop and on a phone, and the page never scrolls sideways.
class PlanPageTest < ApplicationSystemTestCase
  setup do
    Billing::PlanSync.new.run!
    visit new_user_session_path
    sign_in_with_form(users(:one).email, "password123")
    assert_text "Home"
  end

  test "on a laptop the three plans' buttons are on the first screen" do
    resize_window(1280, 800)
    visit admin_plan_path
    assert_selector "#choose-pro button", text: "Choose Pro"
    assert_eventually(-> { "the fonts loaded" }) { evaluate_script("document.fonts.status") == "loaded" }
    bottoms = evaluate_script("['#choose-pro', '#choose-business'].map((id) => document.querySelector(id + ' form button').getBoundingClientRect().bottom)")
    height = evaluate_script("innerHeight")
    bottoms.each { assert_operator _1, :<=, height, "a plan's button is on screen without scrolling" }
  ensure
    page.current_window.resize_to(1400, 1400)
  end

  test "at 390 px the recommended plan's card and button come first, and nothing scrolls sideways" do
    resize_window(390, 844)
    visit admin_plan_path
    assert_selector "#choose-pro button", text: "Choose Pro"
    assert_eventually(-> { "the fonts loaded" }) { evaluate_script("document.fonts.status") == "loaded" }
    first_card = evaluate_script("[...document.querySelectorAll('#choose-plan > div')].sort((a, b) => a.getBoundingClientRect().top - b.getBoundingClientRect().top)[0].id")
    assert_equal "choose-pro", first_card, "on a phone the recommended plan's card comes first"
    bottom = evaluate_script("document.querySelector('#choose-pro form button').getBoundingClientRect().bottom")
    assert_operator bottom, :<=, evaluate_script("innerHeight"), "its button is on screen without scrolling"
    doc, viewport = evaluate_script("[document.documentElement.scrollWidth, document.documentElement.clientWidth]")
    assert_operator doc, :<=, viewport, "the page itself doesn't scroll sideways"
  ensure
    page.current_window.resize_to(1400, 1400) # the browser is shared: later tests expect desktop width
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
