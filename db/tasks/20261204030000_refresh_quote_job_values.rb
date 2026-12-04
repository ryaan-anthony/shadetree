# #507: quote jobs' cached totals count their share of the quote's discounts (QuoteValue). Works
# them out again once, so lists, Home, the client page and the export agree with the job page.
# This was migration 20261202100000 (then 20261204010000), which ran today's Job code against an
# older schema and stopped staging's deploys (ADR 0033). Idempotent (bin/rails jobs:refresh_values
# does the same); nothing on a database without quote jobs.
module Tasks
  class RefreshQuoteJobValues
    # Job.refresh_all_values! commits a business at a time, so no long lock on every job.
    def transaction? = false

    def call
      return unless Tenancy.across_businesses(reason: "after-deploy task: are there quote jobs to refresh") { Job.where.not(quote_id: nil).exists? }

      Job.refresh_all_values!
    end
  end
end
