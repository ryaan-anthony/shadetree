# #580 review: a template's links away from Shadetree are worked out when it's saved
# (MessageTemplate#offsite_links). This fills them in for templates saved before the column existed;
# migration 20261203210000 used to do it (ADR 0033). Idempotent: it writes only templates whose
# stored links differ, and a database without templates that have links has nothing to do.
module Tasks
  class BackfillTemplateOffsiteLinks
    URL = "(https?://|www\\.)".freeze

    def call
      Tenancy.across_businesses(reason: "after-deploy task: backfill message templates' offsite links") do
        MessageTemplate.where("subject ~* :url OR body ~* :url", url: URL).find_each do |template|
          links = MessageTemplate.offsite_links("#{template.subject} #{template.body}")
          template.update_columns(offsite_links: links) if template.offsite_links != links
        end
      end
    end
  end
end
