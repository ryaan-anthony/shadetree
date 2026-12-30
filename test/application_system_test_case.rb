require "test_helper"

# Chrome 157 sometimes reports an element replaced by a Turbo render as "Node with given id does
# not belong to the document" (an UnknownError) instead of a stale element. Capybara retries
# stale elements until its wait time runs out, but not unknown errors, so treat this one as stale.
module StaleNodeAsStaleElement
  def error
    ex = super
    return ex unless ex.is_a?(Selenium::WebDriver::Error::UnknownError) && ex.message.include?("does not belong to the document")

    begin
      raise Selenium::WebDriver::Error::StaleElementReferenceError, ex.message, cause: ex.cause # keeps the remote trace
    rescue Selenium::WebDriver::Error::StaleElementReferenceError => stale
      stale
    end
  end
end
Selenium::WebDriver::Remote::Response.prepend(StaleNodeAsStaleElement)

# Chrome 158 refuses Storage.clearDataForOrigin with origin "*" ("* is not a valid URL"), which
# Capybara sends at the end of every reset, so every system test failed. Capybara only wants
# the cookies gone there (local storage was cleared on the page before it went to about:blank),
# so clear the cookies instead. Remove once Capybara stops sending "*".
module ClearCookiesForWildcardOrigin
  def execute_cdp(cmd, **params)
    return super("Network.clearBrowserCookies") if cmd == "Storage.clearDataForOrigin" && params[:origin] == "*"

    super
  end
end
Selenium::WebDriver::DriverExtensions::HasCDP.prepend(ClearCookiesForWildcardOrigin)

# Headless Chrome answers a window resize before the page's viewport has taken the new size, so
# a page opened (or a control used) straight after can still lay out, and match media queries,
# at the old width: on CI the phone drawer tests saw a desktop-width page (no inert drawer, the
# drawer reset by a late "back to desktop" change). Every resize, from current_window.resize_to
# or manage.window.resize_to, now waits until the viewport has the new width, asking again once.
module ResizeWaitsForViewport
  def resize_to(width, height)
    super
    return if viewport_width_becomes?(width)

    super
    warn "[system test] the viewport didn't take the #{width}px width" unless viewport_width_becomes?(width)
  end

  private

  def viewport_width_becomes?(width, seconds: 5)
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + seconds
    loop do
      return true if @bridge.execute_script("return window.innerWidth") == width
      return false if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline

      sleep 0.05
    end
  end
end
Selenium::WebDriver::Window.prepend(ResizeWaitsForViewport)

class ApplicationSystemTestCase < ActionDispatch::SystemTestCase
  driven_by :selenium, using: :headless_chrome, screen_size: [ 1400, 1400 ] do |options|
    options.add_option("goog:loggingPrefs", { browser: "ALL" }) # so a failure can show the console
    # No CSS transitions (base.css honours reduced motion): the phone drawer's 0.2s slide let a click
    # land where a moving button was about to be, so "Collapse menu" sometimes hit the business switcher.
    options.add_argument("--force-prefers-reduced-motion")
  end

  # Icon-only buttons are named with aria-label; let click_on and assert_button find them.
  Capybara.enable_aria_label = true

  # Start every test with no cookies. Capybara's reset clears the cookies first and only then
  # moves the browser to about:blank, so a response the previous test's page was still waiting
  # for (a fetch, a prefetch, an image) can land in between and store that test's session
  # cookie again. The next test then arrives signed in as a session its rolled-back transaction
  # removed, and Devise sends it to sign in: a client link opened the sign-in page instead of
  # the quote. Clearing again here works because it runs later: after the browser is on
  # about:blank and Capybara has waited for pending requests, so nothing is left to set one.
  def before_setup
    if Capybara::Session.instance_created? && page.driver.browser.respond_to?(:execute_cdp)
      page.driver.browser.execute_cdp("Network.clearBrowserCookies")
      clear_session_storage
    end
    super
  end

  # Start every test with empty session storage too. Capybara clears it on the page before going
  # to about:blank, but leaving that page fires `pagehide`, and the guided tour saves its place
  # there (so a reload resumes it). The next test to open the same page soon after then got the
  # tour back, open over the page: the phone drawer test found the drawer opened by the tour
  # (not inert) whenever the test before it ended mid-tour on Home. A static page of the app's
  # origin, with no scripts of its own, is the only way to reach that origin's storage.
  def clear_session_storage
    server = Capybara.current_session.server
    return unless server

    browser = page.driver.browser
    browser.navigate.to("#{server.base_url}/404.html")
    browser.execute_script("sessionStorage.clear()")
    browser.navigate.to("about:blank")
  end

  # When a test fails, show what the server did meanwhile (requests, status, timing) and the
  # browser's console, so a CI-only failure can be diagnosed from the log. This runs in
  # before_teardown: Rails resets the browser to a blank page before teardown blocks run, so
  # the page state must be read here, while the failing page is still open.
  def before_teardown
    print_failure_diagnostics if failed? && Capybara::Session.instance_created? # no browser, nothing to show
  ensure
    super
  end

  def print_failure_diagnostics
    log = Rails.root.join("log/test.log")
    lines = File.exist?(log) ? File.readlines(log).last(400).grep(/Started|Completed|Error|Processing by/).last(40) : []
    puts "\n--- server requests before the failure ---", lines.join
    console = page.driver.browser.respond_to?(:logs) ? (page.driver.browser.logs.get(:browser) rescue []) : [] # rubocop:disable Style/RescueModifier
    puts "--- browser console ---", console.map { "#{_1.level} #{_1.message}" } if console.any?
    # Which controllers were running, and where focus and typing were, when it failed.
    state = page.evaluate_script(<<~JS) rescue nil # rubocop:disable Style/RescueModifier
      ({ url: location.pathname, ready: document.readyState, loaded: document.documentElement.hasAttribute("data-controllers-loaded"),
         failed: document.documentElement.dataset.controllersFailed,
         controllers: (window.Stimulus?.controllers || []).map((c) => c.identifier),
         focused: document.activeElement?.outerHTML?.slice(0, 200),
         typed: [...document.querySelectorAll("input[type=search], input[type=text], input[type=tel], input[type=email]")].map((i) => i.name + "=" + i.value) })
    JS
    puts "--- page state ---", state.inspect
  rescue StandardError => e
    puts "--- diagnostics failed: #{e.class}: #{e.message}"
  end

  # Wait until every Stimulus controller has loaded (controllers/index.js marks <html>) before
  # the test types or clicks: on a cold CI browser, input before then was lost, so searches
  # never ran and menus never opened.
  def visit(...)
    super
    wait_for_controllers
    ensure_input_reaches_page
  end

  def wait_for_controllers
    assert_selector "html[data-controllers-loaded]", visible: :all, wait: 10
    failed = page.evaluate_script("document.documentElement.dataset.controllersFailed")
    flunk "Controllers failed to load: #{failed}" if failed # fail here, at the cause, not on a later assertion
  end

  # On CI, Chrome 157 sometimes opens a page that never receives WebDriver's keys or clicks: no
  # keydown, pointerdown or click event arrives for as long as a test waits, while the page
  # renders, has focus and runs its scripts. Typing left boxes empty and clicks opened nothing
  # (the flaky schedule and client search tests). Reloading doesn't help; going to a blank page
  # and back does. So check with a harmless key press (Shift) that input arrives, and if it
  # doesn't, load the page afresh once. The page is fetched again from its final URL: a flash
  # set during a redirect is gone, and the GET's side effects (e.g. a client link's view) happen
  # twice. A warning on stderr marks each recovery, so a recovery-only failure is traceable.
  def ensure_input_reaches_page
    return if input_reaches_page?(2)

    url = current_url
    warn "[system test] no input reached #{URI(url).path}; loading it again (#{name})"
    load_afresh(url)
    flunk "The browser isn't delivering keys (and likely clicks) to #{URI(url).path}" unless input_reaches_page?(3)
  end

  def load_afresh(url = current_url)
    page.driver.browser.navigate.to("about:blank")
    page.driver.browser.navigate.to(url)
    wait_for_controllers
  end

  # Drags one thing onto another until the block says it landed. The mouse can go unheard as keys
  # can (above), and then no number of drags on that page lands: each new try is on a fresh page.
  def drag_until_landed(from, to, wait: 8)
    3.times do |try|
      load_afresh if try.positive?
      execute_script("window.__pressed = false; addEventListener('pointerdown', () => { window.__pressed = true }, { capture: true, once: true })")
      find(from).drag_to(to.call)
      return if yield(wait)

      warn "[system test] drag #{try + 1} didn't land; the press #{evaluate_script("window.__pressed") ? "reached" : "never reached"} the page (#{name})"
    end
    flunk "the drag never landed"
  end

  def input_reaches_page?(seconds)
    execute_script("window.__inputSeen = false; addEventListener('keydown', () => { window.__inputSeen = true }, { capture: true, once: true })")
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + seconds
    loop do
      page.driver.browser.action.key_down(:shift).key_up(:shift).perform
      return true if evaluate_script("window.__inputSeen")
      return false if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline

      sleep 0.1
    end
  end

  # Presses a confirm dialog's button (e.g. "Move anyway") until the page shows `outcome`. On CI
  # a click on the dialog was sometimes lost: the dialog stayed open and nothing was sent. Pressing
  # closes the dialog, so a second press only happens when the first one never arrived.
  def press_in_dialog_until(button, outcome)
    page.document.synchronize(15) do
      within("dialog[open]") { click_on button } if page.has_css?("dialog[open]", wait: 0)
      raise Capybara::ExpectationNotMet, "#{button} didn't go through" unless page.has_text?(outcome, wait: 4)
    end
  end

  # Signs in through the form. Signing in loads the next page in full (no Turbo: a new session
  # brings a new CSP nonce, PLT-13); ChromeDriver can report the click as failing because the
  # page it clicked on is already gone, which is fine here.
  def sign_in_with_form(email, password = "password123")
    fill_in "Email", with: email
    fill_in "Password", with: password
    execute_script("window.__signInPage = true")
    begin
      click_button "Sign in" # the navigation has a "Sign in" link too (MKT-01)
    rescue Selenium::WebDriver::Error::UnknownError => error
      raise unless error.message.include?("does not belong to the document")
    end
    wait_for_sign_in_page_to_go
    wait_for_controllers
    ensure_input_reaches_page # a full page load outside visit
  end

  # The click returns before the next page replaces this one, which has its controllers and gets
  # input too: the checks after it could pass here and say nothing about the page the test uses
  # (tooltips and menus on Home then never opened). The marker goes with the page.
  def wait_for_sign_in_page_to_go
    page.document.synchronize(10, errors: [ Capybara::ExpectationNotMet, Selenium::WebDriver::Error::WebDriverError ]) do
      raise Capybara::ExpectationNotMet, "still on the sign-in page" if evaluate_script("window.__signInPage === true")
    end
  end
end
