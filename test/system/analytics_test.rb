require "application_system_test_case"

# MKT-04: Turbo moves between pages without loading them again. A stand-in for fetch records what
# would be reported.
class AnalyticsSystemTest < ApplicationSystemTestCase
  STAND_IN = <<~JS
    window.sent = []
    const real = window.fetch
    window.fetch = (url, options) => {
      if (url !== "/page-views") return real(url, options)
      const { path, referrer } = JSON.parse(options.body)
      window.sent.push(path + (referrer || ""))
      return Promise.resolve(new Response(null, { status: 204 }))
    }
  JS

  setup do
    @original = Analytics.method(:enabled?)
    Analytics.define_singleton_method(:enabled?) { true }
    @script = page.driver.browser.execute_cdp("Page.addScriptToEvaluateOnNewDocument", source: STAND_IN)["identifier"]
  end

  teardown do
    Analytics.define_singleton_method(:enabled?, @original)
    page.driver.browser.execute_cdp("Page.removeScriptToEvaluateOnNewDocument", identifier: @script)
  end

  def sent = page.evaluate_script("window.sent")
  def go(path) = page.execute_script("Turbo.visit(arguments[0])", path)

  test "each opted-in page is counted once, and nothing from the pages Turbo goes to after them" do
    visit pricing_path
    assert_page_views [ pricing_path ]
    go features_path
    assert_page_views [ pricing_path, features_path ]
    go new_user_session_path
    assert_field "Email"
    assert_no_selector "meta[name=page-views]", visible: :all
    assert_page_views [ pricing_path, features_path ]
    page.execute_script("history.back()")
    assert_page_views [ pricing_path, features_path, features_path ]
    go "#{pricing_path}?email=ana@example.com&utm_source=flyer#faq"
    assert_page_views [ pricing_path, features_path, features_path, "#{pricing_path}?utm_source=flyer" ]
  end

  test "the page before it isn't sent when it's one of ours: it can be a client's private link" do
    visit new_user_session_path
    page.execute_script("location.href = arguments[0]", pricing_path) # in full, so there's a referrer
    assert_page_views [ pricing_path ]
    assert_includes page.evaluate_script("document.referrer"), new_user_session_path
  end

  # Not Minitest's assertion inside: Capybara retries only standard errors.
  def assert_page_views(expected)
    page.document.synchronize { sent == expected or raise Capybara::ExpectationNotMet, "expected #{expected}, sent #{sent}" }
    assert_equal expected, sent
  end
end
