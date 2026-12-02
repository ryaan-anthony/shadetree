# #507: quote jobs' cached totals now count their share of the quote's discounts (QuoteValue).
# Works them out again once, so lists, Home, the client page and the export agree with the job page.
# Data only and idempotent (bin/rails jobs:refresh_values does the same); nothing to undo. Outside
# one long transaction: each business is its own (Job.refresh_all_values!).
class RefreshQuoteJobValues < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  def up
    return unless select_value("SELECT 1 FROM jobs WHERE quote_id IS NOT NULL LIMIT 1")

    [ Job, JobLineItem, JobClaim, Quote, QuoteLineItem ].each(&:reset_column_information)
    Job.refresh_all_values!
  end

  def down; end
end
