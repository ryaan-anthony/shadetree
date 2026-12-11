# #580 review: a template's links away from Shadetree are worked out when it's saved (not on every
# load of the operator's Trust page), and an operator can mark them reviewed until they change.
# Also indexes abuse_reports.email_message_id, which its foreign key nullifies.
#
# Schema only. It used to fill in existing templates' links with MessageTemplate.offsite_links,
# application code, which doesn't belong in a migration (AGENTS.md, Migrations). Staging already ran
# that backfill (the 2026-12-04 deploy of 0ac4b0b) and production had no data to change. A data
# change like this is now a rake task the PR asks to run after deploy.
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
