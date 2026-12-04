# Runs the pending after-deploy tasks (ADR 0033) in version order: bin/rails deploy_tasks:run.
# Each task runs in its own transaction (unless it defines `transaction?` as false, for one that
# commits in batches itself) and is recorded once it succeeds, so it never runs again. A failure is
# recorded with its error, reported to the error tracker, and stops the run (Failed): later tasks
# may depend on it. Fix the task in a new release, and the next run picks it up again.
#
# One run at a time per database (a PostgreSQL advisory lock): a second one stops at once. The lock
# belongs to the database session, so it goes when the process ends, however it ends. Output is
# printed as it happens, but `kamal app exec` shows it only once the command has finished.
class DeployTask::Runner
  Failed = Class.new(StandardError)
  LOCK_ID = 7_339_211_604 # any fixed number, only for this lock

  attr_reader :directory, :out

  def initialize(directory: DeployTask::DIRECTORY, out: $stdout)
    @directory = directory
    @out = out
  end

  # The number of tasks run. Raises Failed when one fails (or another run holds the lock).
  def run
    with_lock do
      pending = DeployTask.pending(directory)
      out.puts(pending.empty? ? "No after-deploy tasks to run." : "#{pending.size} after-deploy #{"task".pluralize(pending.size)} to run.")
      pending.each { run_one(_1) }
      pending.size
    end
  end

  # One line per task: done (when, how long), failed (the error), or pending.
  def status
    records = DeployTask.all.index_by(&:version)
    definitions = DeployTask.definitions(directory)
    out.puts "No after-deploy tasks in #{Pathname(directory).relative_path_from(Rails.root)}." if definitions.empty?
    definitions.each do |definition|
      out.puts "#{definition.label}  #{describe(records.delete(definition.version))}"
    end
    records.each_value { out.puts "#{_1.version}_#{_1.name}  #{describe(_1)} (its file is gone)" }
  end

  private

  def run_one(definition)
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    out.puts "Running #{definition.label}..."
    task = definition.build
    duration_ms = nil
    done = proc do
      task.call
      duration_ms = elapsed_ms(started)
      record(definition, ran_at: Time.current, duration_ms:, error: nil)
    end
    # In a transaction, the record commits with the task's changes: "ran" is exact.
    if !task.respond_to?(:transaction?) || task.transaction?
      DeployTask.transaction(requires_new: true, &done)
    else
      done.call
    end
    out.puts "Ran #{definition.label} in #{duration_ms} ms."
  rescue StandardError, ScriptError => e
    record(definition, ran_at: nil, duration_ms: elapsed_ms(started), error: "#{e.class}: #{e.message}".truncate(4000))
    Rails.error.report(e, handled: false, context: { deploy_task: definition.label })
    flush_error_tracker
    raise Failed, "After-deploy task #{definition.label} failed: #{e.class}: #{e.message}. " \
                  "It is recorded as failed and the tasks after it did not run; the release keeps serving. " \
                  "See docs/runbooks/operations.md (After-deploy tasks)."
  end

  def record(definition, **attributes)
    DeployTask.find_or_initialize_by(version: definition.version).update!(name: definition.name, **attributes)
  end

  def describe(record)
    return "pending" if record.nil?
    return "done #{record.ran_at.utc.strftime("%Y-%m-%d %H:%M UTC")} (#{record.duration_ms} ms)" if record.done?

    "FAILED #{record.updated_at.utc.strftime("%Y-%m-%d %H:%M UTC")}: #{record.error}"
  end

  def elapsed_ms(started) = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000).round

  def with_lock
    unless lock_query("SELECT pg_try_advisory_lock($1)")
      raise Failed, "Another run of the after-deploy tasks is in progress on this database; try again when it has finished."
    end

    begin
      yield
    ensure
      lock_query("SELECT pg_advisory_unlock($1)")
    end
  end

  # Never from the query cache: the second run in one process must really take the lock again.
  def lock_query(sql) = DeployTask.connection.uncached { DeployTask.connection.select_value(sql, "DeployTask lock", [ LOCK_ID ]) }

  # A rake task exits right after a failure: send the report before it does.
  def flush_error_tracker
    Sentry.get_current_client&.flush if defined?(Sentry) && Sentry.initialized?
  end
end
