# NTF-08: whether someone can text a client now, at which number, and if not, why. Asked before they
# type, by the same rules the text is sent by (TextMessage#refusal).
class TextComposer
  attr_reader :client

  def initialize(client, by:)
    @client = client
    @by = by
  end

  # The number they last wrote from, or else the one they agreed to; one that said STOP only if there's no other.
  def number
    return @number if defined?(@number)

    recent = IncomingText.for_client(client).where(received_at: TextPolicy::CONVERSATION.ago..).newest_first.pick(:number)
    choices = [ recent, texting.number ].compact.uniq.select { texting.numbers.key?(_1) }
    @number = choices.find { !TextOptOut.stopped?(_1) } || choices.first
  end

  # Nil when they can be texted, or a TextMessage::REASONS key, or no_number.
  def problem
    return @problem if defined?(@problem)

    @problem = number ? refusal(number) : without_a_number
  end

  def ready? = problem.nil?
  def texting = @texting ||= ClientTexting.new(client)

  private

  def refusal(number)
    TextMessage.new(business: client.business, client:, kind: TextKind::REPLY, number:, body: "-", sent_by: @by).refusal
  end

  def without_a_number
    return "no_number" if texting.numbers.empty?
    return "stopped" if texting.state == :stopped

    refusal(texting.choices.keys.first || texting.numbers.keys.first) || "no_consent" # another client wrote from it, not this one
  end
end
