# NTF-06: is the gateway working? A few failures in a row raise one alert an hour
# (Observability.alert, as JobHealth), with counts and codes only. Sending and reading the inbox
# count apart: a user allowed to read but not send would otherwise look fine. The console shows the rest from
# the texts themselves.
module TextGatewayHealth
  UNREACHABLE = "Text gateway can't be reached"
  FAILING = "Texts aren't going out"
  REFUSING = "Text gateway refuses texts"
  IN_A_ROW = 3
  REPEAT = 1.hour
  KEPT = 1.day

  module_function

  def sent(result)
    case result.outcome
    when :sent then clear(FAILING, REFUSING)
    when :refused
      clear(FAILING)
      count(REFUSING, result.code)
    else count(FAILING, result.code)
    end
  end

  def checked(error = nil)
    Rails.cache.write("texts/checked_at", Time.current, expires_in: KEPT) unless error
    error ? count(UNREACHABLE, error) : clear(UNREACHABLE)
  end

  def last_checked_at = Rails.cache.read("texts/checked_at")
  def failing? = [ UNREACHABLE, FAILING, REFUSING ].any? { failing_at?(_1) }
  def failing_at?(kind) = Rails.cache.read(key(kind)).to_i >= IN_A_ROW

  def key(kind) = "texts/failures/#{kind.parameterize}"

  def clear(*kinds) = kinds.each { Rails.cache.delete(key(_1)) }

  def clear_all = clear(UNREACHABLE, FAILING, REFUSING)

  def count(kind, code)
    failures = Rails.cache.increment(key(kind), 1, expires_in: KEPT).to_i
    return if failures < IN_A_ROW
    return unless Rails.cache.write("#{key(kind)}/alerted", true, unless_exist: true, expires_in: REPEAT)

    Observability.alert(kind, failures:, code:)
  end
end
