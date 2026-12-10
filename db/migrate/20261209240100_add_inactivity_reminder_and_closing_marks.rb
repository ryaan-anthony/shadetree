# BIL-07 (#626): when the last reminder went (a business closes no sooner than a day after it),
# and when closing started (the Stripe calls and the deletion run outside the business's lock).
class AddInactivityReminderAndClosingMarks < ActiveRecord::Migration[8.1]
  def change
    change_table :businesses, bulk: true do |t|
      t.datetime :inactivity_reminded_at
      t.datetime :inactivity_closing_at
    end
  end
end
