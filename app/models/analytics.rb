# MKT-04: privacy-respecting analytics with self-hosted Plausible (no cookies, no personal data).
# Configured by ANALYTICS_HOST (https://stats.example.com) and ANALYTICS_DOMAIN (the site as
# registered there); never on in development or test.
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
    "Moved to Free" => "/app/moved-to-free"
  }.freeze

  # The only properties an event may carry, each a short word from a fixed list, never personal data.
  PROPS = %w[via plan cycle trial reason].freeze

  # A full https:// address; anything else leaves analytics off.
  def self.host = ENV["ANALYTICS_HOST"].to_s.chomp("/").presence&.then { _1.match?(%r{\Ahttps://[^/\s]+\z}) ? _1 : nil }
  def self.domain = ENV["ANALYTICS_DOMAIN"].presence
  # config.x.analytics is false in development and test (config/application.rb).
  def self.enabled? = host.present? && domain.present? && Rails.configuration.x.analytics

  # The script tag's source, or nil when analytics is off.
  def self.script_url = enabled? ? "#{host}/js/script.js" : nil

  def self.track(event, request: nil, props: {})
    path = EVENTS.fetch(event)
    props = props.to_h.transform_keys(&:to_s).compact
    unknown = props.keys - PROPS
    raise ArgumentError, "analytics properties not allowed: #{unknown.join(", ")}" if unknown.any?
    return unless enabled?

    args = [ event, "https://#{domain}#{path}", request&.user_agent.to_s.first(512), request&.remote_ip.to_s ]
    args << props.transform_values { _1.to_s.first(40) } if props.any?
    AnalyticsEventJob.perform_later(*args)
  end
end
