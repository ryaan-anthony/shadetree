# #509: run on the current release BEFORE rolling back past it. Releases before #509 only know the
# listed terms, so usual terms like net_14 become a chosen date ("custom"), each due date kept:
#   kamal app exec -d production --reuse "bin/rails invoices:usual_terms_to_custom"
namespace :invoices do
  desc "Before rolling back past #509: usual terms (net_14 and the like) become a chosen date"
  task usual_terms_to_custom: :environment do
    listed = "('due_on_receipt', 'net_7', 'net_15', 'net_30', 'custom')"
    connection = ActiveRecord::Base.connection
    invoices = connection.update("UPDATE invoices SET payment_terms = 'custom' WHERE payment_terms NOT IN #{listed}")
    revisions = connection.update("UPDATE invoice_revisions SET snapshot = jsonb_set(snapshot, '{payment_terms}', '\"custom\"') " \
                                  "WHERE snapshot ? 'payment_terms' AND snapshot->>'payment_terms' NOT IN #{listed}")
    puts "#{invoices} invoices and #{revisions} sent versions now have a chosen date; their due dates are unchanged."
  end
end
