# JOB-10: recurring jobs. A quote can repeat (job_series, one per quote): how often, from which
# date, and until when, with the crew and arrival time each visit takes. Once the quote is
# approved, the series makes a job per occurrence (jobs.series_id + jobs.occurrence, unique
# together, so making one twice is refused by the database and a run is idempotent). Skipped
# occurrences, and those whose date passed before they could be made (missed), are kept on the
# series as occurrence numbers.
class CreateJobSeries < ActiveRecord::Migration[8.1]
  def change
    create_table :job_series do |t|
      t.references :business, null: false, foreign_key: true, index: false
      t.string :uid, null: false, index: { unique: true }
      t.references :quote, null: false, foreign_key: { on_delete: :cascade }, index: { unique: true }
      t.string :frequency, null: false, default: "weekly"
      t.integer :interval_months, null: false, default: 3 # "Every N months"
      t.date :starts_on
      t.string :ends, null: false, default: "count"
      t.integer :occurrences_count
      t.date :ends_on
      t.string :timing, null: false, default: "anytime"
      t.string :start_time # "HH:MM", on each visit's own date in the job's zone
      t.string :window_end_time
      t.integer :duration_minutes, null: false, default: 60
      t.bigint :crew_ids, array: true, null: false, default: []
      t.integer :skipped, array: true, null: false, default: []
      t.integer :missed, array: true, null: false, default: []
      t.datetime :started_at
      t.datetime :stopped_at
      t.date :stopped_after # the last date that still happens
      t.references :stopped_by, foreign_key: { to_table: :users, on_delete: :nullify }, index: false
      t.string :stop_reason # nil: staff; "client_erased"
      t.datetime :failed_at # the nightly run's first failure in a row (cleared by a run that works)
      t.string :failure # what went wrong, for the office
      t.timestamps
      t.index %i[business_id stopped_at]
      t.check_constraint "frequency IN ('weekly', 'every_2_weeks', 'monthly', 'months')", name: "job_series_frequency"
      t.check_constraint "ends IN ('count', 'date', 'never')", name: "job_series_ends"
      t.check_constraint "interval_months BETWEEN 2 AND 12", name: "job_series_interval_months"
      t.check_constraint "timing IN ('exact', 'window', 'anytime')", name: "job_series_timing"
    end

    add_reference :jobs, :series, foreign_key: { to_table: :job_series }, index: false
    add_column :jobs, :occurrence, :integer
    add_index :jobs, %i[series_id occurrence], unique: true, where: "series_id IS NOT NULL"
    add_check_constraint :jobs, "(series_id IS NULL) = (occurrence IS NULL)", name: "jobs_series_occurrence"

    # The series' history is the quote's (QuoteEvent).
    reversible do |dir|
      dir.up { quote_event_kinds(OLD_KINDS + SERIES_KINDS) }
      dir.down { quote_event_kinds(OLD_KINDS) }
    end
  end

  OLD_KINDS = %w[archived unarchived expiry_extended duplicated revised repriced ready_for_review sent_without_review].freeze
  SERIES_KINDS = %w[series_started series_jobs_made series_missed series_schedule_emailed series_schedule_not_emailed occurrence_skipped series_stopped series_failed].freeze

  def quote_event_kinds(kinds)
    remove_check_constraint :quote_events, name: "quote_events_kind"
    add_check_constraint :quote_events, "kind IN (#{kinds.map { "'#{_1}'" }.join(", ")})", name: "quote_events_kind"
  end
end
