# MKT-04: privacy-respecting analytics with self-hosted Plausible (no cookies, no personal data).
# Configured by ANALYTICS_HOST (https://stats.example.com), ANALYTICS_DOMAIN (the site as registered
# there) and ANALYTICS_SCRIPT (the site's own script, /js/pa-….js, from its Site Installation page);
# only ever on in production.
#
# Page views come from Plausible's script on public marketing pages only (never the staff app
# or client pages). The funnel's later steps happen in the app, so they're sent from the
# server: Analytics.track("Business Created", request:). Only the event name and a fixed,
# id-free address go out, with the visitor's browser and IP, which Plausible uses only to make
# a daily anonymous ID (it keeps neither). No cookies. Pages opt in to the script with
# `content_for :analytics, "on"` (public marketing pages and sign-up; never pages with tokens).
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

  # A full https:// address; anything else leaves analytics off.
  def self.host = ENV["ANALYTICS_HOST"].to_s.chomp("/").presence&.then { _1.match?(%r{\Ahttps://[^/\s]+\z}) ? _1 : nil }
  def self.domain = ENV["ANALYTICS_DOMAIN"].presence
  # config.x.analytics is false in development and test (config/application.rb); staging runs
  # production's image, so the deploy's own name for the environment decides.
  def self.enabled? = host.present? && domain.present? && Rails.configuration.x.analytics && ENV["APP_ENVIRONMENT"] == "production"

  # The page-view script's address (app/javascript/analytics.js loads it), or nil when it's off.
  def self.script_url = enabled? && ENV["ANALYTICS_SCRIPT"].to_s.match?(%r{\A/js/[\w.-]+\.js\z}) ? "#{host}#{ENV["ANALYTICS_SCRIPT"]}" : nil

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

    args = [ event, "https://#{domain}#{path}", request&.user_agent.to_s.first(512), request&.remote_ip.to_s ]
    args << props if props.any?
    AnalyticsEventJob.perform_later(*args)
  end
end
