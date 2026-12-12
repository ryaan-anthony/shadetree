# BIL-08 (#626): a Free business nobody has used for 6 months is told it will be closed in 30
# days, reminded 7 days and 1 day before, and deleted on the date unless someone signs in.
class AddInactivityClosureToBusinesses < ActiveRecord::Migration[8.1]
  def change
    change_table :businesses, bulk: true do |t|
      t.datetime :inactivity_counted_from # the 6 months start no earlier than this (moved to Free, a closure called off)
      t.datetime :inactivity_notice_at # the closure notice went out
      t.datetime :inactivity_closes_at # when the business is deleted, unless someone signs in first
      t.integer :inactivity_reminded_days # the last reminder sent (7, then 1)
    end
    add_index :businesses, :inactivity_closes_at, where: "inactivity_closes_at IS NOT NULL"
  end
end
