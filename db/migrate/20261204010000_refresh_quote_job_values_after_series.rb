# #507: quote jobs' cached totals count their share of the quote's discounts (QuoteValue).
#
# This migration used to call Job.refresh_all_values!, application code that may read tables later
# migrations create (as 20261202100000 did, which stopped staging's deploys from 2026-12-02). The
# refresh is now the after-deploy task db/tasks/20261204030000_refresh_quote_job_values.rb (ADR
# 0033), which runs once every migration has run. Data only; nothing to undo.
class RefreshQuoteJobValuesAfterSeries < ActiveRecord::Migration[8.1]
  def up; end

  def down; end
end
