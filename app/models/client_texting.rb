# NTF-07: whether a client gets texts, and at which number, for their page and before sending.
#
#   ClientTexting.new(client).state  # => :on, :not_asked, :stopped or :no_number
class ClientTexting
  attr_reader :client

  def initialize(client) = @client = client

  def consent = defined?(@consent) ? @consent : (@consent = TextConsent.active.find_by(client:))

  # Their numbers that can get texts, as they were typed, by the number.
  def numbers = @numbers ||= client.contact_methods.select(&:phone?).to_h { [ TextNumber.normalize(_1.value), _1.value ] }.except(nil)

  def number = consent&.number

  # Those they could be texted at instead, or at first: not one that said STOP.
  def choices = @choices ||= numbers.except(number).reject { |digits, _| TextOptOut.stopped?(digits) }

  def state
    return :no_number if numbers.empty?
    return :stopped if TextOptOut.stopped?(number) || (consent.nil? && numbers.keys.all? { TextOptOut.stopped?(_1) })

    consent ? :on : :not_asked
  end
end
