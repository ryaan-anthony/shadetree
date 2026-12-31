# NTF-06: text messages through our own gateway (ADR 0036). text_messages: each text a business
# sends. text_opt_outs: numbers that replied STOP, for every business, since clients see one
# number. incoming_texts: what the gateway received; it has a business once we know whose it is.
class CreateTextMessages < ActiveRecord::Migration[8.1]
  def change
    create_table :text_messages do |t|
      t.references :business, null: false, foreign_key: true
      t.string :uid, null: false
      t.references :client, foreign_key: { on_delete: :nullify }
      t.references :related, polymorphic: true
      t.string :number, null: false
      t.string :kind, null: false
      t.text :body, null: false
      t.string :status, null: false, default: "queued"
      t.string :reason
      t.string :error_code
      t.integer :priority, null: false, default: 5
      t.integer :attempts, null: false, default: 0
      t.integer :parts
      t.datetime :next_attempt_at
      t.datetime :expires_at, null: false
      t.datetime :attempted_at
      t.datetime :sent_at
      t.datetime :failed_at
      t.timestamps
      t.index %i[business_id uid], unique: true
      t.index %i[number created_at]
      t.index %i[priority id], where: "status = 'queued'", name: "index_text_messages_on_queue"
      t.index :attempted_at
      t.index :attempted_at, where: "status = 'sending'", name: "index_text_messages_on_sending"
      t.index :sent_at
      t.check_constraint "status IN ('queued', 'sending', 'sent', 'not_sent')", name: "text_messages_status"
    end

    create_table :text_opt_outs do |t|
      t.string :number, null: false, index: { unique: true }
      t.string :keyword, null: false
      t.datetime :opted_out_at, null: false
      t.datetime :opted_in_at
      t.timestamps
    end

    create_table :incoming_texts do |t|
      t.string :uid, null: false, index: { unique: true }
      t.references :business, foreign_key: true
      t.string :number
      t.string :sender, null: false
      t.text :body, null: false
      t.string :body_digest, null: false
      t.string :gateway_key, index: { unique: true }
      t.boolean :webhook_seen, null: false, default: false
      t.string :status, null: false
      t.string :reason
      t.datetime :received_at, null: false
      t.datetime :handed_over_at
      t.timestamps
      t.index %i[status received_at]
      t.index :received_at
      t.index %i[sender body_digest created_at]
      t.check_constraint "status IN ('received', 'command', 'unclear', 'quarantined')", name: "incoming_texts_status"
    end

    add_column :businesses, :texts_paused_at, :datetime
  end
end
