# One time a quote went to its client (QTE-04): by email or as a link staff copied to send
# themselves. The first send marks the quote sent; resends are recorded the same way.
class QuoteSend < ApplicationRecord
  include BusinessOwned

  CHANNELS = %w[email link text].freeze

  belongs_to_business_record :quote
  belongs_to :user, optional: true
  belongs_to :email_message, optional: true

  validates :channel, inclusion: { in: CHANNELS }

  scope :recent, -> { order(created_at: :desc, id: :desc) }

  # NTF-09: a text opens in the sender's own messages app; whether they tapped Send there isn't known.
  def channel_label = { "email" => "Emailed to #{recipient}", "text" => "Opened as a text to #{recipient}" }.fetch(channel, "Link copied")
end
