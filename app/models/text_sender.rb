# NTF-06: sends the queued texts, one at a time across all businesses, at the pace set in the
# console. One phone line sends for everyone, and a carrier blocks a line that sends in bursts.
#
#   TextSender.send_next  # => seconds until it's worth trying again, or nil when nothing waits
#
# A text is marked "sending" and saved before the gateway is asked, so one whose outcome is lost
# (the app stopped, the router didn't answer) is never sent again.
class TextSender
  RETRY_AFTER = [ 30.seconds, 2.minutes, 10.minutes, 30.minutes ].freeze
  LOST_AFTER = 5.minutes
  DAY_FULL_WAIT = 10.minutes
  LOCK = 7_306_001 # pg advisory lock: one worker picks at a time

  Wait = Data.define(:seconds)

  def self.send_next = TextMessage.across { new.send_next }

  def self.gap = 60.0 / [ PlatformSetting.get("texts_per_minute").to_i, 1 ].max

  def self.sent_today = TextMessage.across { TextMessage.unscoped.went_out.where(attempted_at: 24.hours.ago..).count }

  def send_next
    gateway = TextGateway.adapter or return close_waiting # before a text is taken: settings that can't be right hold it, not lose it
    picked = pick
    return picked&.seconds if picked.nil? || picked.is_a?(Wait)

    record(picked, gateway.send_text(number: picked.number, body: picked.body))
    wait_for_next
  rescue TextGateway::Error => error
    TextGatewayHealth.sent(TextGateway::Result.new(outcome: :retry, code: error.message))
    nil
  end

  private

  def texts = TextMessage.unscoped

  # Off, or not set up: what's queued isn't kept to go out later, whatever it waits for. If that changed
  # a moment ago, it's left for the next run.
  def close_waiting
    TextMessage.transaction do
      TextMessage.connection.execute("SELECT pg_advisory_xact_lock(#{LOCK})")
      next if TextGateway.configured?

      reason = TextGateway.on? ? "not_set_up" : "switched_off"
      texts.queued.find_each { _1.not_sent!(reason) }
    end
    nil
  end

  # The next text to go, marked as sending; or how long to wait; or nil.
  def pick
    TextMessage.transaction do
      TextMessage.connection.execute("SELECT pg_advisory_xact_lock(#{LOCK})")
      texts.where(status: "sending", attempted_at: ..LOST_AFTER.ago).find_each { _1.not_sent!("uncertain", code: "lost") }
      texts.queued.where(expires_at: ..Time.current).find_each { _1.not_sent!("expired") }
      next if PlatformSetting.get("texts_paused")

      text = next_sendable or next (Wait.new(wait_for_next) if texts.queued.exists?)
      wait = pace
      next Wait.new(wait) if wait
      next Wait.new(DAY_FULL_WAIT) if !text.automatic? && self.class.sent_today >= PlatformSetting.get("texts_per_day").to_i

      text.update!(status: "sending", attempted_at: Time.current, attempts: text.attempts + 1)
      text
    end
  end

  # First by priority, then oldest. Those that can't go any more (a STOP, a switch) are closed on the way.
  def next_sendable
    due = texts.queued.where("next_attempt_at IS NULL OR next_attempt_at <= ?", Time.current).order(:priority, :id)
    seen = [] # one look at each, whatever happens to it
    while (text = due.where.not(id: seen).limit(1).to_a.first) # a new query each time: a relation remembers its first
      seen << text.id
      if (reason = text.refusal) then text.not_sent!(reason)
      elsif (opens = TextPolicy.hold_until(text)) then text.wait_until!(opens) # it waited past the hours
      else return text
      end
    end
  end

  # Seconds until the line is free, or nil.
  def pace
    return self.class.gap if texts.exists?(status: "sending")

    last = texts.maximum(:attempted_at) or return
    left = last + self.class.gap - Time.current
    left if left.positive?
  end

  def wait_for_next
    return if texts.queued.none?
    return self.class.gap if texts.queued.exists?([ "next_attempt_at IS NULL OR next_attempt_at <= ?", Time.current ])

    [ texts.queued.minimum(:next_attempt_at) - Time.current, self.class.gap ].max
  end

  def record(text, result)
    case result.outcome
    when :sent then text.sent!(parts: result.parts)
    when :refused then text.not_sent!("refused", code: result.code)
    when :uncertain then text.not_sent!("uncertain", code: result.code)
    else
      wait = RETRY_AFTER[text.attempts - 1]
      wait ? text.retry_at!(wait.from_now, code: result.code) : text.not_sent!("gateway_down", code: result.code)
    end
    TextGatewayHealth.sent(result)
    Observability.log(:info, "texts.send", outcome: result.outcome.to_s, code: result.code, text: text.uid)
  end
end
