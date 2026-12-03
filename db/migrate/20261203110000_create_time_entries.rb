# JOB-11: time tracking on client work.
#
# - time_entries: one stretch of someone's time on a visit (and so its job): a timer (stopped_at
#   empty while it runs) or typed. The hourly job line it counts towards, if the job has one.
#   check_time: a timer left running, stopped at 12 hours; offline: started without signal, with
#   the phone's start time. reminded_at: the end-of-hours reminder, sent once. removed_at: taken
#   out (kept, with its history). One running timer per person per business (the partial index).
# - time_entry_changes: every change to an entry, who made it, when, and the values it had before.
# - businesses.time_rounding_minutes / time_over_estimate: Settings → Jobs.
# - job_line_items.extra_hours_for_id: "Bill actual hours": the job's own line for hours past the
#   estimate of that hourly line. over_estimate: the setting an hourly line was completed under, so a
#   later change to the setting doesn't move work already completed.
class CreateTimeEntries < ActiveRecord::Migration[8.1]
  def change
    create_table :time_entries do |t|
      t.references :business, null: false, foreign_key: true
      t.string :uid, null: false
      t.references :user, null: false, foreign_key: true
      t.references :job, null: false, foreign_key: { on_delete: :cascade }
      t.references :visit, null: false, foreign_key: { on_delete: :cascade }
      t.references :job_line_item, foreign_key: { on_delete: :nullify }
      t.datetime :started_at, null: false
      t.datetime :stopped_at
      t.string :source, null: false, default: "timer"
      t.boolean :check_time, null: false, default: false
      t.boolean :offline, null: false, default: false
      t.datetime :reminded_at
      t.datetime :removed_at
      t.references :created_by, foreign_key: { to_table: :users }
      t.timestamps
      t.index %i[business_id uid], unique: true
      t.index %i[business_id user_id], unique: true, where: "stopped_at IS NULL AND removed_at IS NULL", name: "index_time_entries_one_running"
      t.check_constraint "source IN ('timer', 'typed')", name: "time_entries_source"
      t.check_constraint "stopped_at IS NULL OR stopped_at >= started_at", name: "time_entries_order"
    end

    create_table :time_entry_changes do |t|
      t.references :business, null: false, foreign_key: true
      t.references :time_entry, null: false, foreign_key: { on_delete: :cascade }
      t.references :user, foreign_key: true
      t.string :action, null: false
      t.datetime :previous_started_at
      t.datetime :previous_stopped_at
      t.bigint :previous_job_line_item_id
      t.datetime :created_at, null: false
    end

    add_column :businesses, :time_rounding_minutes, :integer, null: false, default: 15
    add_column :businesses, :time_over_estimate, :string, null: false, default: "cap"
    add_check_constraint :businesses, "time_rounding_minutes IN (1, 5, 6, 10, 15, 30)", name: "businesses_time_rounding"
    add_check_constraint :businesses, "time_over_estimate IN ('cap', 'bill_actual')", name: "businesses_time_over_estimate"

    add_reference :job_line_items, :extra_hours_for, foreign_key: { to_table: :job_line_items, on_delete: :nullify }
    add_column :job_line_items, :over_estimate, :string
  end
end
