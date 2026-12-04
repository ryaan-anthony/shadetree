# #507: a quote's jobs are valued after their share of the quote's discounts (QuoteValue). This
# works out every quote job's cached totals again, so lists, Home, the client page and the export
# agree with the job page. Idempotent; the after-deploy task db/tasks/20261204030000_refresh_quote_job_values.rb runs it once.
#   bin/rails jobs:refresh_values
namespace :jobs do
  desc "Work out quote jobs' cached totals again (#507)"
  task refresh_values: :environment do
    puts "#{Job.refresh_all_values!} quotes' jobs checked."
  end
end
