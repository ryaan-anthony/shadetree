# NTF-06: a Teltonika router's API (RutOS). Its certificate is its own, so it's checked by its
# SHA-256 fingerprint, before the password is sent. Sign-ins pile up on the router until they
# expire, so each piece of work signs in, does it, and signs out.
#
# The router answers "success" once its modem takes a text; it never says that it arrived.
class TextGateway::Rutos
  OPEN_TIMEOUT = 5
  READ_TIMEOUT = 25 # the modem can take a while over a long text
  # Nothing was sent when connecting fails, so these are safe to try again.
  CONNECT_ERRORS = [ Net::OpenTimeout, SystemCallError, SocketError, OpenSSL::SSL::SSLError, IOError, Timeout::Error ].freeze
  # After the text was handed over, these leave it unknown.
  LOST_ERRORS = [ Net::ReadTimeout, Net::WriteTimeout, SystemCallError, OpenSSL::SSL::SSLError, IOError, Timeout::Error, Net::HTTPBadResponse, Net::ProtocolError ].freeze
  SESSION_CODES = [ 120, 121, 123 ].freeze # signed out, or not allowed

  def self.from_env
    new(url: ENV.fetch("SMS_GATEWAY_URL"), username: ENV.fetch("SMS_GATEWAY_USERNAME"), password: ENV.fetch("SMS_GATEWAY_PASSWORD"),
        fingerprint: ENV.fetch("SMS_GATEWAY_FINGERPRINT"), modem: ENV["SMS_GATEWAY_MODEM"].presence)
  end

  def initialize(url:, username:, password:, fingerprint:, modem: nil)
    @uri = URI.parse(url.to_s.strip)
    raise TextGateway::Error, "SMS_GATEWAY_URL must start with https://" unless @uri.is_a?(URI::HTTPS) && @uri.host.present?

    @fingerprint = fingerprint.to_s.sub(/\A.*=/, "").delete("^0-9a-fA-F").downcase
    raise TextGateway::Error, "SMS_GATEWAY_FINGERPRINT must be a SHA-256 fingerprint" unless @fingerprint.length == 64

    @username, @password, @modem = username, password, modem
  end

  def send_text(number:, body:)
    handed_over = false
    session do
      payload = { data: { number: TextNumber.e164(number), message: body, modem: modem } }
      handed_over = true
      status, data = post("/api/messages/actions/send", payload)
      sent_result(status, data)
    end
  rescue *LOST_ERRORS, *CONNECT_ERRORS => error
    TextGateway::Result.new(outcome: handed_over ? :uncertain : :retry, code: error.class.name.demodulize.underscore)
  rescue TextGateway::Error => error
    TextGateway::Result.new(outcome: :retry, code: error.message)
  end

  # What the SIM and router hold. Its dates have no zone: the router is set to UTC (the runbook). The router reuses ids once a text is deleted, so the key has its date too.
  def inbox
    reach do
      session do
        texts = checked(get("/api/messages/status"))["data"] || []
        raise TextGateway::Error, "inbox_unreadable" unless texts.is_a?(Array) && texts.all?(Hash)

        texts.filter_map { received(_1) }
      end
    end
  end

  # ids: Received#id.
  def remove(ids)
    return if ids.empty?

    reach do
      session do
        ids.map { _1.split("|", 2) }.group_by(&:first).each do |modem_id, pairs|
          checked(post("/api/messages/actions/remove_messages", { data: { modem_id:, sms_id: pairs.map(&:last) } }))
        end
      end
    end
  end

  private

  def reach
    yield
  rescue *LOST_ERRORS, *CONNECT_ERRORS => error
    raise TextGateway::Error, error.class.name.demodulize.underscore
  end

  def session
    http = connection
    http.start
    @http = http
    @token = sign_in
    yield
  ensure
    sign_out
    close(http)
    @http = @token = nil
  end

  # What it was asked is answered by now: trouble hanging up changes nothing.
  def close(http)
    http.finish if http&.started?
  rescue *LOST_ERRORS
    nil
  end

  def connection
    Net::HTTP.new(@uri.host, @uri.port, nil).tap do |http| # nil: never through a proxy
      http.use_ssl = true
      http.open_timeout = http.ssl_timeout = OPEN_TIMEOUT
      http.read_timeout = http.write_timeout = READ_TIMEOUT
      http.max_retries = 0 # a text must never be posted twice
      http.verify_mode = OpenSSL::SSL::VERIFY_PEER
      http.verify_hostname = false # the fingerprint names the router
      http.verify_callback = ->(_ok, store) { store.error_depth.positive? || fingerprint?(store.current_cert) }
    end
  end

  def fingerprint?(certificate)
    certificate.present? && ActiveSupport::SecurityUtils.secure_compare(OpenSSL::Digest::SHA256.hexdigest(certificate.to_der), @fingerprint)
  end

  def sign_in
    status, data = post("/api/login", { username: @username, password: @password })
    token = data.dig("data", "token") if data["data"].is_a?(Hash)
    raise TextGateway::Error, "sign_in_#{status}" unless status == 200 && token.present?

    token
  end

  def sign_out
    post("/api/logout", {}) if @token
  rescue StandardError
    nil # it expires by itself in five minutes
  end

  def modem
    @modem ||= begin
      _, data = get("/api/modems/status")
      Array(data["data"]).filter_map { _1["id"] if _1.is_a?(Hash) }.first || "1-1"
    end
  end

  # A clear "no" is refused. A server error after it was handed over could be either.
  def sent_result(status, data)
    code = error_code(status, data)
    if data["success"] == true && status == 200
      parts = data.dig("data", "sms_used") if data["data"].is_a?(Hash)
      TextGateway::Result.new(outcome: :sent, parts: parts.is_a?(Integer) ? parts : nil)
    elsif status.in?([ 401, 403, 404, 429 ]) || SESSION_CODES.include?(first_error(data)["code"])
      TextGateway::Result.new(outcome: :retry, code:) # the router's sign-in or permissions, not the number
    elsif data["success"] == false && status < 500
      TextGateway::Result.new(outcome: :refused, code:)
    else
      TextGateway::Result.new(outcome: :uncertain, code:)
    end
  end

  def first_error(data) = Array(data["errors"]).first.then { _1.is_a?(Hash) ? _1 : {} }

  # Numbers only: the router's words could quote the text.
  def error_code(status, data) = [ "http_#{status}", first_error(data)["code"].to_s[/\A\d{1,6}\z/] ].compact.join("_")

  def checked((status, data))
    raise TextGateway::Error, error_code(status, data) unless status == 200 && data["success"] == true

    data
  end

  def received(message)
    return unless message.is_a?(Hash) && message["id"].present? && message["sender"].present?

    id = "#{message["modem_id"].presence || modem}|#{message["id"]}"
    TextGateway::Received.new(id:, key: OpenSSL::Digest::SHA256.hexdigest([ id, message["sender"], message["date"] ].join("|")),
                              sender: message["sender"].to_s, body: message["message"].to_s, received_at: time(message["date"]))
  end

  def time(value)
    ActiveSupport::TimeZone["UTC"].parse(value.to_s)
  rescue ArgumentError
    nil
  end

  def get(path) = request(Net::HTTP::Get.new(path))
  def post(path, body) = request(Net::HTTP::Post.new(path).tap { _1.body = body.to_json })

  # => [status, parsed body]; {} for a body that isn't JSON.
  def request(request)
    request["Content-Type"] = request["Accept"] = "application/json"
    request["Authorization"] = "Bearer #{@token}" if @token
    response = @http.request(request)
    data = JSON.parse(response.body.to_s)
    [ response.code.to_i, data.is_a?(Hash) ? data : {} ]
  rescue JSON::ParserError
    [ response.code.to_i, {} ]
  end
end
