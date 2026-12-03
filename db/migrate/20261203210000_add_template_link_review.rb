# #580 review: a template's links away from Shadetree are worked out when it's saved (not on every
# load of the operator's Trust page), and an operator can mark them reviewed until they change.
# Also indexes abuse_reports.email_message_id, which its foreign key nullifies.
class AddTemplateLinkReview < ActiveRecord::Migration[8.1]
  class Template < ActiveRecord::Base
    self.table_name = "message_templates"
  end

  def up
    add_column :message_templates, :offsite_links, :jsonb, default: [], null: false
    add_column :message_templates, :links_reviewed_digest, :string
    add_index :abuse_reports, :email_message_id

    Template.reset_column_information
    Template.where("subject ~* :url OR body ~* :url", url: "(https?://|www\\.)").find_each do |template|
      template.update_columns(offsite_links: MessageTemplate.offsite_links("#{template.subject} #{template.body}"))
    end
  end

  def down
    remove_index :abuse_reports, :email_message_id
    remove_column :message_templates, :links_reviewed_digest
    remove_column :message_templates, :offsite_links
  end
end
