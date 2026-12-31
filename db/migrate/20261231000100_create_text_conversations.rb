# NTF-08: one text conversation per client, whose client an incoming text is from, numbers a business
# blocked, and what happens when a client with no open work texts.
class CreateTextConversations < ActiveRecord::Migration[8.1]
  def change
    create_table :text_conversations do |t|
      t.references :business, null: false, foreign_key: true
      t.references :client, null: false, foreign_key: true, index: { unique: true }
      t.string :number, null: false
      t.datetime :last_text_at, null: false
      t.datetime :unread_since
      t.datetime :notified_at
      t.datetime :done_at
      t.timestamps
      t.index %i[business_id last_text_at]
    end

    create_table :text_blocks do |t|
      t.references :business, null: false, foreign_key: true, index: false
      t.string :number, null: false
      t.references :blocked_by, foreign_key: { to_table: :users, on_delete: :nullify }
      t.timestamps
      t.index %i[business_id number], unique: true
    end

    add_reference :incoming_texts, :client, foreign_key: { on_delete: :nullify }
    add_reference :incoming_texts, :returned_by, foreign_key: { to_table: :businesses, on_delete: :nullify }

    add_reference :incoming_texts, :service_request, foreign_key: { on_delete: :nullify }

    change_table :businesses, bulk: true do |t|
      t.string :text_idle_action, null: false, default: "notify"
      t.text :text_idle_reply
    end

    remove_check_constraint :service_requests, "source IN ('form', 'phone', 'email', 'walk_in', 'other')", name: "service_requests_source"
    add_check_constraint :service_requests, "source IN ('form', 'phone', 'email', 'walk_in', 'text', 'other')", name: "service_requests_source"
  end
end
