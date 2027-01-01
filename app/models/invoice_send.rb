# One time an invoice went to its client (PAY-02): by email or as a link staff copied to send
# themselves, as quotes record theirs (QTE-04). The first send marks the invoice sent.
class InvoiceSend < ApplicationRecord
  include BusinessOwned

  CHANNELS = %w[email link text].freeze

  belongs_to_business_record :invoice
  belongs_to :user, optional: true
  belongs_to :email_message, optional: true

  validates :channel, inclusion: { in: CHANNELS }

  scope :recent, -> { order(created_at: :desc, id: :desc) }

  # NTF-09: a text opens in the sender's own messages app; whether they tapped Send there isn't known.
  def channel_label = { "email" => "Emailed to #{recipient}", "text" => "Opened as a text to #{recipient}" }.fetch(channel, "Link copied")
end
