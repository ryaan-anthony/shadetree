require "test_helper"

# NTF-06: the router's API, over real TLS against a small server with its own certificate.
class TextGateway::RutosTest < ActiveSupport::TestCase
  KEY = OpenSSL::PKey::RSA.new(2048)

  setup do
    @certificate = OpenSSL::X509::Certificate.new.tap do |cert|
      cert.version, cert.serial = 2, 1
      cert.subject = cert.issuer = OpenSSL::X509::Name.parse("/CN=router")
      cert.public_key, cert.not_before, cert.not_after = KEY.public_key, 1.year.ago, 1.day.ago # expired, as old routers' are
      cert.sign(KEY, OpenSSL::Digest.new("SHA256"))
    end
    @requests = []
    @answers = {
      "/api/login" => [ 200, { success: true, data: { token: "tok", expires: 299 } } ], "/api/logout" => [ 200, { success: true } ],
      "/api/modems/status" => [ 200, { success: true, data: [ { id: "2-1" } ] } ],
      "/api/messages/actions/send" => [ 200, { success: true, data: { sms_used: 2 } } ]
    }
    context = OpenSSL::SSL::SSLContext.new
    context.cert, context.key = @certificate, KEY
    tcp = TCPServer.new("127.0.0.1", 0)
    @port = tcp.addr[1]
    @server = OpenSSL::SSL::SSLServer.new(tcp, context)
    @thread = Thread.new { loop { serve(@server.accept) rescue nil } }
  end

  teardown do
    @thread.kill
    @server.close
  end

  def serve(socket)
    while (line = socket.gets)
      path = line.split[1]
      headers = {}
      while (header = socket.gets.to_s.chomp).present?
        name, value = header.split(": ", 2)
        headers[name.downcase] = value
      end
      body = socket.read(headers["content-length"].to_i)
      @requests << [ path, headers["authorization"], body.present? ? JSON.parse(body) : nil ]
      answer = @answers.fetch(path)
      break if answer == :hang_up

      status, data = answer
      json = data.is_a?(String) ? data : data.to_json
      socket.write "HTTP/1.1 #{status} X\r\nContent-Type: application/json\r\nContent-Length: #{json.bytesize}\r\n\r\n#{json}"
    end
  ensure
    socket.close
  end

  def gateway(fingerprint: OpenSSL::Digest::SHA256.hexdigest(@certificate.to_der), **)
    TextGateway::Rutos.new(url: "https://127.0.0.1:#{@port}", username: "app", password: "pw", fingerprint:, **)
  end

  def send_text(**) = gateway(**).send_text(number: "2155550100", body: "Hi")

  test "signs in, sends to the first modem, and signs out" do
    result = send_text
    assert_equal [ :sent, 2 ], [ result.outcome, result.parts ]
    assert_equal %w[/api/login /api/modems/status /api/messages/actions/send /api/logout], @requests.map(&:first)
    assert_equal [ "Bearer tok", { "data" => { "number" => "+12155550100", "message" => "Hi", "modem" => "2-1" } } ], @requests[2].drop(1)
  end

  test "another router's certificate is refused before the password is sent" do
    result = send_text(fingerprint: "ab" * 32)
    assert_equal :retry, result.outcome
    assert_empty @requests
  end

  test "takes the fingerprint as openssl prints it" do
    printed = "sha256 Fingerprint=" + OpenSSL::Digest::SHA256.hexdigest(@certificate.to_der).upcase.scan(/../).join(":")
    assert_equal :sent, send_text(fingerprint: printed, modem: "1-1").outcome
  end

  test "settings that can't be right are refused" do
    assert_raises(TextGateway::Error) { gateway(fingerprint: "abc") }
    assert_raises(TextGateway::Error) { TextGateway::Rutos.new(url: "http://127.0.0.1", username: "a", password: "b", fingerprint: "ab" * 32) }
  end

  test "each failure says whether it's safe to send again" do
    path = "/api/messages/actions/send"
    { [ 422, { success: false, errors: [ { code: 113, error: "Bad number +12155550100" } ] } ] => [ :refused, "http_422_113" ],
      [ 403, { success: false, errors: [ { code: 120, error: "Unauthorized" } ] } ] => [ :retry, "http_403_120" ],
      [ 500, "oops" ] => [ :uncertain, "http_500" ], [ 200, "not json" ] => [ :uncertain, "http_200" ] }.each do |answer, expected|
      @answers[path] = answer
      assert_equal expected, send_text(modem: "1-1").then { [ _1.outcome, _1.code ] }
    end
    @answers[path] = :hang_up
    assert_equal :uncertain, send_text(modem: "1-1").outcome
    assert_equal 5, @requests.count { _1.first == path }, "never posted twice"
    @answers["/api/login"] = [ 401, { success: false } ]
    assert_equal [ :retry, "sign_in_401" ], send_text.then { [ _1.outcome, _1.code ] }
    @thread.kill
    @server.close
    assert_equal :retry, send_text.outcome
  end

  test "trouble hanging up after the router took a text doesn't send it again" do
    finish = Net::HTTP.instance_method(:finish)
    Net::HTTP.define_method(:finish) { raise IOError, "closed" }
    assert_equal :sent, send_text(modem: "1-1").outcome
  ensure
    Net::HTTP.define_method(:finish, finish)
  end

  test "reads the inbox and removes texts by modem" do
    @answers["/api/messages/status"] = [ 200, { success: true, data: [ { id: "1", modem_id: "2-1", sender: "+12155550100", date: "Wed Dec 30 09:12:01 2026", message: "yes", status: "new" } ] } ]
    @answers["/api/messages/actions/remove_messages"] = [ 200, { success: true } ]
    text = gateway.inbox.sole
    assert_equal [ "2-1|1", "+12155550100", "yes" ], [ text.id, text.sender, text.body ]
    gateway.remove([ text.id ])
    assert_equal({ "data" => { "modem_id" => "2-1", "sms_id" => [ "1" ] } }, @requests.find { _1.first.end_with?("remove_messages") }.last)
    assert_equal Time.utc(2026, 12, 30, 9, 12, 1), text.received_at
    { [ 403, { success: false } ] => "http_403", [ 200, { success: true, data: { a: 1 } } ] => "inbox_unreadable" }.each do |answer, message|
      @answers["/api/messages/status"] = answer
      assert_equal message, assert_raises(TextGateway::Error) { gateway.inbox }.message
    end
  end
end
