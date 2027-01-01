# MKT-04: privacy-respecting analytics with self-hosted Plausible (no cookies, no personal data).
# Configured by ANALYTICS_HOST (where our servers reach it, such as http://plausible.internal:8000;
# visitors never see it) and ANALYTICS_DOMAIN (the site as registered there); only ever on in
# production. Nothing of Plausible's runs in a page.
#
# Page views come from public marketing pages and sign-up only (never the staff app, client pages or
# pages with tokens): a page opts in with `content_for :analytics, "on"`, app/javascript/analytics.js
# posts its address to us, and page_view passes it on. The funnel's later steps happen in the app, so
# they're sent from the server: Analytics.track("Business Created", request:). Both carry the
# visitor's browser and IP, which Plausible uses only to make a daily anonymous ID (it keeps
# neither), and no ids. No cookies.
#
# #614: activation and trial-to-paid happen away from the visitor's browser (a client's approval,
# a Stripe webhook, a background job), so those events are sent without a request: no browser or
# IP at all, only the event, its fixed address and a few properties from PROPS (plan, cycle,
# reason; never ids, names or amounts). Funnel sends them once per business.
module Analytics
  EVENTS = {
    "Sign-up Completed" => "/app/signed-up",
    "Business Created" => "/app/business-created",
    "First Quote Sent" => "/app/first-quote-sent",
    "First Quote Approved" => "/app/first-quote-approved",
    "First Job Scheduled" => "/app/first-job-scheduled",
    "First Client Served" => "/app/first-client-served",
    "First Payment Recorded" => "/app/first-payment-recorded",
    "Plan Subscribed" => "/app/plan-subscribed",
    "Moved to Free" => "/app/moved-to-free",
    "Trial Extended" => "/app/trial-extended", # #617: the Owner's one self-serve extension
    "Test Sent" => "/app/test-sent" # #618: a member tried it on themselves
  }.freeze

  # The only properties an event may carry, and the values each allows: words from a fixed list
  # (plan keys are an operator's, so a pattern), never personal data.
  PROPS = {
    "via" => %w[quote_approved visit_scheduled invoice_sent],
    "workflow" => Business::WORKFLOWS.keys, # #618
    "kind" => %w[quote invoice], # #618: what a test sent was
    "plan" => /\A[a-z0-9_]{1,40}\z/,
    "cycle" => %w[monthly yearly],
    "trial" => %w[during after none],
    "reason" => %w[trial_ended subscription_ended unpaid comp_ended other]
  }.freeze

  # The controllers whose pages opt in, and the parts of an address's query Plausible reports.
  PAGES = %w[home pricing about features contact help legal users/registrations].freeze
  CAMPAIGN = /\A(utm_\w{1,20}|ref|source)\z/

  # An address with no path; anything else leaves analytics off.
  def self.host = ENV["ANALYTICS_HOST"].to_s.chomp("/").presence&.then { _1.match?(%r{\Ahttps?://[A-Za-z0-9.-]+(:\d{1,5})?\z}) ? _1 : nil }
  def self.domain = ENV["ANALYTICS_DOMAIN"].presence
  # config.x.analytics is false in development and test (config/application.rb); staging runs
  # production's image, so the deploy's own name for the environment decides.
  def self.enabled? = host.present? && domain.present? && Rails.configuration.x.analytics && ENV["APP_ENVIRONMENT"] == "production"

  # path: as the browser says, so it's checked here: one of our public pages, and only campaign tags
  # in its query. referrer: another site's address, without its query.
  def self.page_view(path:, referrer:, request:)
    return unless enabled?

    uri = URI.parse(path.to_s.first(1000))
    return unless uri.host.nil? && uri.path.to_s.start_with?("/") && public_page?(uri.path)

    query = Rack::Utils.parse_query(uri.query).select { |key, value| key.match?(CAMPAIGN) && value.is_a?(String) }.transform_values { _1.first(100) }
    page = uri.path == "/" ? "/" : uri.path.chomp("/")
    url = "https://#{domain}#{page}#{"?#{query.to_query}" if query.any?}"
    AnalyticsEventJob.perform_later("pageview", url, browser(request), request.remote_ip.to_s, {}, other_site(referrer))
  rescue URI::InvalidURIError, ArgumentError
    nil # not an address
  end

  def self.public_page?(path)
    route = Rails.application.routes.recognize_path(path, method: :get)
    route[:format].nil? && route[:controller].in?(PAGES) && (route[:controller] != "users/registrations" || route[:action] == "new")
  rescue ActionController::RoutingError
    false
  end

  # A header can hold any bytes, and a job's arguments must be text.
  def self.browser(request) = request&.user_agent.to_s.dup.force_encoding(Encoding::UTF_8).scrub("").first(512)
  private_class_method :browser

  # The site someone came from, not the page. Ours is left out.
  def self.other_site(referrer)
    uri = URI.parse(referrer.to_s.first(1000))
    "#{uri.scheme}://#{uri.host}/" if uri.is_a?(URI::HTTP) && uri.host.present? && uri.host != domain && !uri.host.end_with?(".#{domain}")
  rescue URI::InvalidURIError
    nil
  end
  private_class_method :other_site

  # The event's properties as strings, after checking the event and each property against
  # EVENTS and PROPS; raises ArgumentError (or KeyError for an unknown event) otherwise.
  def self.checked_props(event, props)
    EVENTS.fetch(event)
    props.to_h.to_h { [ _1.to_s, _2&.to_s ] }.compact.each do |key, value|
      allowed = PROPS.fetch(key) { raise ArgumentError, "analytics property not allowed: #{key}" }
      ok = allowed.is_a?(Regexp) ? allowed.match?(value) : allowed.include?(value)
      raise ArgumentError, "analytics property #{key} can't be #{value.first(40).inspect}" unless ok
    end
  end

  def self.track(event, request: nil, props: {})
    path = EVENTS.fetch(event)
    props = checked_props(event, props)
    return unless enabled?

    args = [ event, "https://#{domain}#{path}", browser(request), request&.remote_ip.to_s ]
    args << props if props.any?
    AnalyticsEventJob.perform_later(*args)
  end
end
