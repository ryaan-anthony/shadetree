# NTF-08: a client's conversation as it's shown: texts both ways, oldest first.
#
#   thread = TextThread.new(client, limit: 50)
#   thread.items  # => [Item(at:, text:, incoming:, answers:)]
class TextThread
  PAGE = 50
  MAX = 1000

  Item = Data.define(:at, :text, :incoming, :answers) do
    def incoming? = incoming
    def key = "#{incoming ? "in" : "out"}-#{text.id}"
  end

  attr_reader :client, :limit

  def initialize(client, limit: PAGE)
    @client = client
    @limit = limit.to_i.clamp(PAGE, MAX)
  end

  def items = @items ||= with_answers(all.last(limit))
  def more? = all.size > limit && limit < MAX

  # When they texted STOP, if it still holds. It covers every business, so it's shown to each.
  def stopped_at = defined?(@stopped_at) ? @stopped_at : (@stopped_at = TextOptOut.stopped_at(numbers))

  # Changes whenever what's shown does.
  def version = Digest::SHA256.hexdigest([ items.map { [ _1.key, _1.text.updated_at.to_f ] }, stopped_at.to_f ].to_json).first(16)

  private

  def all
    @all ||= begin
      incoming = IncomingText.for_client(client).newest_first.limit(limit + 1).map { Item.new(at: _1.received_at, text: _1, incoming: true, answers: nil) }
      outgoing = shown.includes(:related, :sent_by).order(created_at: :desc, id: :desc).limit(limit + 1).map { Item.new(at: _1.sent_at || _1.attempted_at || _1.created_at, text: _1, incoming: false, answers: nil) }
      (incoming + outgoing).sort_by { [ _1.at, _1.incoming ? 1 : 0, _1.text.id ] }
    end
  end

  # All a person wrote, and the automatic ones that went or are waiting to (the rest went by email).
  def shown
    texts = TextMessage.where(client:).from_a_business
    texts.where(kind: TextKind::REPLY).or(texts.merge(TextMessage.went_out)).or(texts.where(status: "queued"))
  end

  # A reply most likely answers the last text that went before it.
  def with_answers(items)
    last = nil
    items.map do |item|
      next item.with(answers: last) if item.incoming?

      last = item.text unless item.text.not_sent? && item.text.reason != "uncertain"
      item
    end
  end

  def numbers = client.contact_methods.select(&:phone?).filter_map { TextNumber.normalize(_1.value) } | items.map { _1.text.number }.compact.uniq
end
