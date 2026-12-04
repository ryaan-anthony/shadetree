# #580 review: a template's links away from Shadetree are worked out when it's saved (not on every
# load of the operator's Trust page), and an operator can mark them reviewed until they change.
# Also indexes abuse_reports.email_message_id, which its foreign key nullifies.
#
# Schema only. Existing templates' links are filled in by the after-deploy task
# db/tasks/20261204030100_backfill_template_offsite_links.rb (ADR 0033): working them out is
# application code, which doesn't belong in a migration.
class AddTemplateLinkReview < ActiveRecord::Migration[8.1]
  def up
    add_column :message_templates, :offsite_links, :jsonb, default: [], null: false
    add_column :message_templates, :links_reviewed_digest, :string
    add_index :abuse_reports, :email_message_id
  end

  def down
    remove_index :abuse_reports, :email_message_id
    remove_column :message_templates, :links_reviewed_digest
    remove_column :message_templates, :offsite_links
  end
end
