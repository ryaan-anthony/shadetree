# #507: quote jobs' cached totals count their share of the quote's discounts (QuoteValue). Works them
# out again once, so lists, Home, the client page and the export agree with the job page.
#
# Moved here from 20261202100000, which ran today's Job code before the tables that code reads
# (job_series) existed. Keep this the newest migration that uses application models, and keep it
# skipping empty databases. Data only and idempotent (bin/rails jobs:refresh_values does the same);
# nothing to undo. Outside one long transaction: each business is its own (Job.refresh_all_values!).
class RefreshQuoteJobValuesAfterSeries < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  def up
    return unless select_value("SELECT 1 FROM jobs WHERE quote_id IS NOT NULL LIMIT 1")

    ActiveRecord::Base.descendants.each(&:reset_column_information)
    Job.refresh_all_values!
  end

  def down; end
end
