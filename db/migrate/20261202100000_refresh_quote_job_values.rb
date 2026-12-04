# #507: quote jobs' cached totals now count their share of the quote's discounts (QuoteValue).
#
# This migration used to call Job.refresh_all_values! here. That runs today's application code
# against the schema as it was on 2026-12-02, and today's code reads tables created by later
# migrations (job_series, 20261203090000), so on a database with quote jobs it failed and staging
# could not deploy. The refresh now runs once every migration has run, in
# 20261204010000_refresh_quote_job_values_after_series. Data only; nothing to undo.
class RefreshQuoteJobValues < ActiveRecord::Migration[8.1]
  def up; end

  def down; end
end
