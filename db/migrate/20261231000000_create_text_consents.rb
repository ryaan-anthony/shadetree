# NTF-07: who agreed to be texted, when, how and to which words, kept after it ends; and each
# business's choices: which texts go out, its hours, and whether its owners were told this period
# that its texts are running out. sent_by: who pressed Send, whose texts don't wait for the hours.
class CreateTextConsents < ActiveRecord::Migration[8.1]
  def change
    create_table :text_consents do |t|
      t.references :business, null: false, foreign_key: true
      t.references :client, null: false, foreign_key: true, index: false
      t.string :number, null: false
      t.string :source, null: false
      t.string :how
      t.text :wording, null: false
      t.references :service_request, foreign_key: { on_delete: :nullify }
      t.references :recorded_by, foreign_key: { to_table: :users, on_delete: :nullify }
      t.datetime :given_at, null: false
      t.datetime :ended_at
      t.string :ended_reason
      t.references :ended_by, foreign_key: { to_table: :users, on_delete: :nullify }
      t.timestamps
      t.index :client_id
      t.index :client_id, unique: true, where: "ended_at IS NULL", name: "index_text_consents_one_active_per_client"
      t.check_constraint "source IN ('request_form', 'staff')", name: "text_consents_source"
    end

    change_table :businesses, bulk: true do |t|
      t.jsonb :text_choices, null: false, default: {}
      t.integer :text_hours_from, null: false, default: 480
      t.integer :text_hours_until, null: false, default: 1260
      t.boolean :text_any_time, null: false, default: false
      t.datetime :text_notice_period
      t.integer :text_notice_level, null: false, default: 0
    end
    # The words they agreed to on the form, for staff to act on when it isn't recorded by itself.
    add_column :service_requests, :text_wording, :text
    # News of a visit that begins before the business's hours do: never held for them.
    add_column :text_messages, :any_time, :boolean, null: false, default: false
    add_reference :text_messages, :sent_by, foreign_key: { to_table: :users, on_delete: :nullify }
    add_index :text_messages, %i[business_id attempted_at]
  end
end
