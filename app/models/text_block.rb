# NTF-08: a number a business doesn't want to hear from. Its texts go to the quarantine instead, and
# the business can't text it until it's unblocked. A STOP from it still counts.
class TextBlock < ApplicationRecord
  include BusinessOwned

  self.filter_attributes += %i[number]

  belongs_to :blocked_by, class_name: "User", optional: true

  validates :number, format: { with: TextNumber::FORMAT }, uniqueness: { scope: :business_id }

  def self.on?(business, number) = exists?(business_id: business.id, number:)
end
