require "application_system_test_case"

# MKT-04: Plausible's script outlives the page it loaded on (Turbo). A stand-in for it, following the
# parts of its interface we use, records what would be sent.
class AnalyticsSystemTest < ApplicationSystemTestCase
  STAND_IN = <<~JS
    window.sent = []
    const options = window.plausible.o
    window.plausible = (name) => { const event = options.transformRequest({ n: name, u: location.pathname }); if (event) window.sent.push(event.u) }
    window.capturesByItself = options.autoCapturePageviews
  JS

  setup do
    @file = Rails.public_path.join("analytics-stand-in-#{Process.pid}.js").tap { _1.write(STAND_IN) }
    @original = Analytics.method(:script_url)
    path = "/#{@file.basename}"
    Analytics.define_singleton_method(:script_url) { path }
  end

  teardown do
    Analytics.define_singleton_method(:script_url, @original)
    @file.delete
  end

  def sent = page.evaluate_script("window.sent")
  def go(path) = page.execute_script("Turbo.visit(arguments[0])", path)

  test "each opted-in page is counted once, and nothing from the pages Turbo goes to after them" do
    visit pricing_path
    assert_page_views [ pricing_path ]
    assert_equal false, page.evaluate_script("window.capturesByItself")
    go features_path
    assert_page_views [ pricing_path, features_path ]
    go new_user_session_path
    assert_field "Email"
    assert_no_selector "meta[name=analytics-script]", visible: :all
    page.execute_script("plausible('Form: Submission')")
    assert_page_views [ pricing_path, features_path ]
    go pricing_path
    assert_page_views [ pricing_path, features_path, pricing_path ]
  end

  # The script keeps the list only while Turbo hasn't loaded a page in full.
  def assert_page_views(expected)
    page.document.synchronize(Capybara.default_max_wait_time, errors: [ Minitest::Assertion ]) { assert_equal expected, sent }
  end
end
