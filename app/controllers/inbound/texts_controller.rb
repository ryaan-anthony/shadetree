# NTF-06: the text gateway's webhook (docs/runbooks/text-messages.md). The router posts a form (or
# JSON) with sender, message and secret. The secret is its only credential, so there's no session or
# CSRF token. It's called over the local network at the server's own address: a request that came
# through Cloudflare is "not found", so the public site has no such page.
#
# Nothing from it is logged: no number, text or IP. Only failed secrets are rate limited, per IP.
module Inbound
  class TextsController < ActionController::API
    FAILURES_PER_MINUTE = 30
    MAX_BYTES = 32.kilobytes

    wrap_parameters false # the body is read here, capped; never parsed into params

    # Before the request is logged: an empty params hash instead of the text.
    def process_action(...)
      request.set_header("action_dispatch.request.request_parameters", {})
      super
    end

    def create
      return head :not_found if TextGateway.webhook_secret.nil? || !TextGateway.on? || request.headers["CF-Ray"].present? || request.headers["CF-Connecting-IP"].present?
      return reject(:too_many_requests, "rate_limited", count: false) if failures >= FAILURES_PER_MINUTE

      request.body.rewind
      body = request.body.read(MAX_BYTES + 1).to_s
      return reject(413, "too_large") if body.bytesize > MAX_BYTES

      fields = parse(body)
      return reject(:unauthorized, "bad_secret") unless ActiveSupport::SecurityUtils.secure_compare(fields["secret"].to_s, TextGateway.webhook_secret)
      return reject(:unprocessable_content, "unreadable", count: false) if fields["sender"].blank?

      text = IncomingText.receive(sender: fields["sender"], body: fields["message"])
      Observability.log(:info, "texts.received", outcome: text ? text.status : "duplicate")
      head :no_content
    end

    private

    def parse(body)
      fields = request.media_type == "application/json" ? JSON.parse(body) : URI.decode_www_form(body.b.gsub(/[^\x00-\x7F]/n) { format("%%%02X", _1.ord) }).to_h # accents may come as they are
      fields.is_a?(Hash) ? fields : {}
    rescue JSON::ParserError, ArgumentError
      {}
    end

    def failures_key = "texts:failures:#{request.remote_ip}"

    def failures = Rails.cache.read(failures_key).to_i

    def reject(status, reason, count: true)
      Rails.cache.increment(failures_key, 1, expires_in: 1.minute) if count
      Observability.log(:warn, "texts.rejected", reason:)
      head status
    end
  end
end
