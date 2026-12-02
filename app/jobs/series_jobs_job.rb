# JOB-10: nightly (config/recurring.yml), each business's recurring quotes make the jobs now due:
# the next occurrence plus HORIZON_DAYS ahead (JobSeries#make_due!). Each business under its own
# tenant; one business's (or one series') problem is reported and never stops the rest. Running it
# again makes nothing more: occurrence numbers already made are skipped under the series' lock.
class SeriesJobsJob < ApplicationJob
  queue_as :default

  def perform
    ids = Tenancy.across_businesses(reason: "recurring jobs: which businesses have running series") do
      JobSeries.where(stopped_at: nil).distinct.pluck(:business_id)
    end
    Business.where(id: ids).find_each do |business|
      next unless business.active?

      Tenancy.with_business(business) { JobSeries.make_all_due! }
    rescue StandardError => e
      Rails.error.report(e, context: { business_id: business.id, job: self.class.name })
    end
  end
end
