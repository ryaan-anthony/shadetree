# #673 (D3): a new account's client email over the day's limit is held until the next day
# ("daily_limit"); blank is #580's hold for Shadetree's check. released_at counts a released email
# toward the day it went out.
class AddHoldReasonToEmailMessages < ActiveRecord::Migration[8.1]
  def change
    add_column :email_messages, :hold_reason, :string
    add_column :email_messages, :released_at, :datetime
    add_check_constraint :email_messages, "hold_reason IS NULL OR hold_reason = 'daily_limit'", name: "email_messages_hold_reason"
  end
end
