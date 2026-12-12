# #673: why a business's client email waits for Shadetree's check: a rename (#580), scam wording
# in its first 14 days, or clients' reports. The detail says what was found, for the operator.
class AddSendReviewReasonToBusinesses < ActiveRecord::Migration[8.1]
  def change
    add_column :businesses, :send_review_reason, :string
    add_column :businesses, :send_review_detail, :string
  end
end
