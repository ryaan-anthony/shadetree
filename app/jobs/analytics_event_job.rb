require "net/http"

# MKT-04: sends one page view or funnel event to Plausible's events API. Analytics never gets in the way of
# the app: a network failure or a refusal is logged and dropped, never retried into a backlog.
class AnalyticsEventJob < ApplicationJob
  queue_as :default
  # One at a time and after everything else, so a slow Plausible never holds up a client's email.
  queue_with_priority 10
  limits_concurrency to: 1, key: "analytics"
  self.log_arguments = false # the visitor's IP and browser stay out of the logs
  NETWORK_ERRORS = [ Net::OpenTimeout, Net::ReadTimeout, SocketError, SystemCallError, OpenSSL::SSL::SSLError, EOFError ].freeze
  discard_on(*NETWORK_ERRORS) do |job, error|
    Rails.logger.warn("[analytics] #{job.arguments.first} not sent: #{error.class}: #{error.message}")
  end

  # props (#614): a few fixed-list words (Analytics::PROPS). The visitor's address goes in
  # X-Plausible-IP, the first header Plausible reads: behind Cloudflare, X-Forwarded-For loses to
  # CF-Connecting-IP, which is this server's, so every event would look like one visitor. Without a
  # visitor (ip blank), it isn't sent.
  def perform(event, url, user_agent, ip, props = {}, referrer = nil)
    uri = URI("#{Analytics.host}/api/event")
    headers = { "Content-Type" => "application/json", "User-Agent" => user_agent.presence || "Shadetree" }
    headers["X-Plausible-IP"] = ip if ip.present?
    request = Net::HTTP::Post.new(uri, headers)
    request.body = { name: event, url:, domain: Analytics.domain, props: props.presence, referrer: }.compact.to_json
    response = Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https", open_timeout: 3, read_timeout: 3) { _1.request(request) }
    Rails.logger.warn("[analytics] #{event} refused: HTTP #{response.code}") unless response.is_a?(Net::HTTPSuccess)
  end
end
