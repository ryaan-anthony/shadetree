# #509: run on the current release BEFORE rolling back past it. Releases before #509 only know the
# listed terms, so usual terms like net_14 become a chosen date ("custom"), each due date kept.
# They also ignore an auto-invoice step's "keep it as a draft" choice and would email the invoice,
# so automations with that choice are switched off (listed, for the owners to be told):
#   kamal app exec -d production --reuse "bin/rails invoices:usual_terms_to_custom"
namespace :invoices do
  desc "Before rolling back past #509: usual terms become a chosen date; draft-only auto-invoice rules are switched off"
  task usual_terms_to_custom: :environment do
    listed = "('due_on_receipt', 'net_7', 'net_15', 'net_30', 'custom')"
    connection = ActiveRecord::Base.connection
    invoices = connection.update("UPDATE invoices SET payment_terms = 'custom' WHERE payment_terms NOT IN #{listed}")
    revisions = connection.update("UPDATE invoice_revisions SET snapshot = jsonb_set(snapshot, '{payment_terms}', '\"custom\"') " \
                                  "WHERE snapshot ? 'payment_terms' AND snapshot->>'payment_terms' NOT IN #{listed}")
    puts "#{invoices} invoices and #{revisions} sent versions now have a chosen date; their due dates are unchanged."

    Tenancy.across_businesses(reason: "#509 rollback: switch off auto-invoice rules that keep a draft") do
      rules = AutomationRule.active.where("actions @> ?", [ { type: "invoice_job", mode: "draft" } ].to_json)
                            .includes(:business).order(:business_id, :id).to_a
      rules.each do |rule|
        rule.update!(enabled: false)
        puts "Switched off: business #{rule.business_id} (#{rule.business.name}) | #{rule.name}"
      end
      puts "#{rules.size} automations that keep invoices as drafts are switched off; an older release would email those invoices."
    end
  end
end
