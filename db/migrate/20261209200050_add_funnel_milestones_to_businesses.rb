# #614: when each business first reached each step of the funnel, set once by the code that
# reaches it (Funnel), so the operator console's funnel is worked out from the database rather
# than from analytics. first_quote_sent_at (ACC-05) already exists. Businesses created before
# this keep NULLs until `bin/rails funnel:backfill` fills them from their records.
class AddFunnelMilestonesToBusinesses < ActiveRecord::Migration[8.1]
  def change
    add_column :businesses, :first_quote_approved_at, :datetime
    add_column :businesses, :first_visit_scheduled_at, :datetime
    add_column :businesses, :first_invoice_sent_at, :datetime
    add_column :businesses, :first_client_served_at, :datetime
    add_column :businesses, :first_payment_recorded_at, :datetime
    add_column :businesses, :subscribed_at, :datetime
    add_index :businesses, :created_at
  end
end
