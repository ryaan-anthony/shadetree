# JOB-13 (#650): a series can repeat a job instead of a quote, for businesses with Quotes off.
# It's anchored on the job it was set up on (occurrence 1) and keeps a copy of that job's work
# (template), so editing or completing the first job doesn't change the visits still to come.
# history holds what a quote's activity would (there's no quote to hold it).
class AnchorJobSeriesOnJobs < ActiveRecord::Migration[8.1]
  def change
    change_column_null :job_series, :quote_id, true
    # No foreign key: jobs.series_id already points at job_series, and a key back would make a
    # cycle that deleting a business (children first, OPS-04) can't order. Jobs are never deleted.
    add_reference :job_series, :anchor_job, index: { unique: true }
    add_column :job_series, :template, :jsonb, default: {}, null: false
    add_column :job_series, :history, :jsonb, default: [], null: false
    add_check_constraint :job_series, "(quote_id IS NULL) <> (anchor_job_id IS NULL)", name: "job_series_one_anchor"
  end
end
