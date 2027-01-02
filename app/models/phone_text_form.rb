# NTF-09: what staff fill in to text a quote or invoice from their own phone. Shadetree sends nothing: it
# opens the phone's messages app with this, and the document's link at the end.
class PhoneTextForm
  include ActiveModel::Model
  include ActiveModel::Attributes

  # Room for a few sentences: the whole text travels in a link, and in the code a computer shows.
  MAX_MESSAGE = 400
  # Emoji and some alphabets take several times the room of a letter there.
  MAX_ENCODED = 1_200

  attribute :to, :string
  attribute :message, :string

  validates :to, presence: { message: "is needed: add the client's phone number" }
  validates :message, presence: true, length: { maximum: MAX_MESSAGE }
  validate :number_can_be_texted
  validate :message_fits

  def to = super.to_s.strip.presence
  def message = super.to_s.strip.presence

  # The message with the client's link after it.
  def body(url) = [ message, url ].join(message.end_with?(":") ? " " : "\n")

  private

  def message_fits
    return if message.nil? || errors.include?(:message)

    errors.add(:message, "is too long to text. Shorten it, or use fewer emoji") if [ ERB::Util.url_encode(message), message.to_json ].any? { _1.bytesize > MAX_ENCODED }
  end

  def number_can_be_texted
    errors.add(:to, "isn't a phone number we can text") if to && !ApplicationController.helpers.phone_href(to)
  end
end
