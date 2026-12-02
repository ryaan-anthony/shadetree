# QA round 3, client trust:
# - #581: a sent quote or invoice keeps the business and client details it went out with
#   (sent_details), so later edits to either don't change what the client was sent;
# - #580: a business renamed after it has sent documents has its client email held for an
#   operator's quick check (send_review_*, email_messages.held_delivery and the "held" status),
#   and clients can report an email or page (abuse_reports);
# - #582: a priced catalog line a technician adds on site says who added it, for the office's notice.
class AddClientTrust < ActiveRecord::Migration[8.1]
  STATUSES = %w[queued held sent delivered bounced complained failed suppressed].freeze
  OLD_STATUSES = STATUSES - %w[held]

  def up
    execute "SET LOCAL lock_timeout = '5s'"
    add_column :quotes, :sent_details, :jsonb, default: {}, null: false
    add_column :invoices, :sent_details, :jsonb, default: {}, null: false

    add_reference :job_line_items, :added_on_site_by, foreign_key: { to_table: :users, on_delete: :nullify }, index: false

    add_column :businesses, :send_review_requested_at, :datetime
    add_column :businesses, :send_review_previous_name, :string

    add_column :email_messages, :held_delivery, :jsonb
    remove_check_constraint :email_messages, name: "email_messages_status"
    add_check_constraint :email_messages, "status IN (#{STATUSES.map { "'#{_1}'" }.join(", ")})", name: "email_messages_status", validate: false
    validate_check_constraint :email_messages, name: "email_messages_status"

    create_table :abuse_reports do |t|
      t.string :uid, null: false, index: { unique: true }
      t.references :business, null: false, foreign_key: { on_delete: :cascade }
      t.string :document_type
      t.bigint :document_id
      t.references :email_message, foreign_key: { on_delete: :nullify }, index: false
      t.string :source, null: false
      t.text :note, null: false
      t.string :reporter_email
      t.string :ip_address
      t.string :user_agent
      t.datetime :handled_at
      t.references :handled_by, foreign_key: { to_table: :users, on_delete: :nullify }, index: false
      t.timestamps
      t.index %i[handled_at created_at]
      t.check_constraint "source IN ('email', 'page')", name: "abuse_reports_source"
    end
  end

  def down
    drop_table :abuse_reports
    execute "UPDATE email_messages SET status = 'failed' WHERE status = 'held'"
    remove_check_constraint :email_messages, name: "email_messages_status"
    add_check_constraint :email_messages, "status IN (#{OLD_STATUSES.map { "'#{_1}'" }.join(", ")})", name: "email_messages_status"
    remove_column :email_messages, :held_delivery
    remove_column :businesses, :send_review_previous_name
    remove_column :businesses, :send_review_requested_at
    remove_reference :job_line_items, :added_on_site_by, foreign_key: { to_table: :users }
    remove_column :invoices, :sent_details
    remove_column :quotes, :sent_details
  end
end
