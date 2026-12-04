# #507: quote jobs' cached totals count their share of the quote's discounts (QuoteValue).
#
# This migration used to call Job.refresh_all_values!: application code, which may read tables later
# migrations create (as 20261202100000 did, which stopped staging's deploys from 2026-12-02). Staging
# already ran the refresh (the 2026-12-04 deploy of 0ac4b0b), and production had no data to change,
# so it is empty now. A data change like this is now a rake task the PR asks to run after deploy
# (here: bin/rails jobs:refresh_values; AGENTS.md, Migrations). Nothing to undo.
class RefreshQuoteJobValuesAfterSeries < ActiveRecord::Migration[8.1]
  def up; end

  def down; end
end
