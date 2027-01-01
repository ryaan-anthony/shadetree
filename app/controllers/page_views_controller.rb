# MKT-04: a visitor's browser says which public page it opened (app/javascript/analytics.js), and we
# pass it on to our Plausible, which only our servers can reach. Only pages that opt in are passed on,
# without anything private in their address (Analytics.page_view). Anyone can post here, so it's rate
# limited, and it answers the same whatever comes of it.
class PageViewsController < ActionController::API
  MAX_BYTES = 4.kilobytes

  include ActionController::RateLimiting
  wrap_parameters false # the body is read here, capped, not parsed into params
  rate_limit to: 60, within: 1.minute, by: -> { request.remote_ip }, name: "visitor", with: -> { head :no_content }
  rate_limit to: 600, within: 1.minute, by: -> { "everyone" }, name: "everyone", with: -> { head :no_content }

  # Before the request is logged: an empty params hash instead of the parsed body.
  def process_action(...)
    request.set_header("action_dispatch.request.request_parameters", {})
    super
  end

  def create
    request.body.rewind
    data = JSON.parse(request.body.read(MAX_BYTES).to_s) rescue nil # rubocop:disable Style/RescueModifier
    Analytics.page_view(path: data["path"], referrer: data["referrer"], request:) if data.is_a?(Hash)
    head :no_content
  end
end
