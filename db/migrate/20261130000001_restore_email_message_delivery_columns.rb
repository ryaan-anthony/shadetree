# The PLT-07 migration reset never recreated email_messages.delivered_at and complained_at, or the
# 'delivered' and 'complained' statuses, though db/schema.rb (and every database loaded from it)
# has them and EmailMessage writes them. A database built by running the migrations was missing
# them. This brings such a database in line; where they already exist, it changes nothing.
class RestoreEmailMessageDeliveryColumns < ActiveRecord::Migration[8.1]
  STATUSES = %w[queued sent delivered bounced complained failed suppressed].freeze

  def up
    execute "SET LOCAL lock_timeout = '5s'"
    add_column :email_messages, :delivered_at, :datetime, if_not_exists: true
    add_column :email_messages, :complained_at, :datetime, if_not_exists: true
    remove_check_constraint :email_messages, name: "email_messages_status", if_exists: true
    add_check_constraint :email_messages, "status IN (#{STATUSES.map { "'#{_1}'" }.join(", ")})",
                         name: "email_messages_status", validate: false
    validate_check_constraint :email_messages, name: "email_messages_status"
  end

  def down
    # Nothing to undo: the columns and statuses belong in the schema either way.
  end
end
