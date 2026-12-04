require "test_helper"

# ADR 0033: after-deploy tasks run once each, oldest first, and a failure is recorded and stops the run.
class DeployTaskTest < ActiveSupport::TestCase
  CALLS = []

  setup do
    CALLS.clear
    @dir = Pathname(Dir.mktmpdir("deploy-tasks"))
    @out = StringIO.new
  end

  teardown { FileUtils.rm_rf(@dir) }

  def task(version, name, body)
    @dir.join("#{version}_#{name}.rb").write(<<~RUBY)
      module Tasks
        class #{name.camelize}
          def call
            #{body}
          end
        end
      end
    RUBY
  end

  def runner = DeployTask::Runner.new(directory: @dir, out: @out)

  test "pending tasks run in version order, each once, and are recorded" do
    task "20990102000000", "deploy_task_test_second", "DeployTaskTest::CALLS << :second"
    task "20990101000000", "deploy_task_test_first", "DeployTaskTest::CALLS << :first"

    assert_equal 2, runner.run
    assert_equal %i[first second], CALLS
    assert_equal %w[20990101000000 20990102000000], DeployTask.done.order(:version).pluck(:version)
    record = DeployTask.find_by!(version: "20990101000000")
    assert_equal "deploy_task_test_first", record.name
    assert_nil record.error
    assert_operator record.duration_ms, :>=, 0

    assert_equal 0, runner.run, "nothing runs twice"
    assert_equal %i[first second], CALLS
    assert_match "No after-deploy tasks to run.", @out.string
  end

  test "a task added with an older version than one already run still runs" do
    task "20990105000000", "deploy_task_test_late", "DeployTaskTest::CALLS << :late"
    runner.run
    task "20990101000000", "deploy_task_test_early", "DeployTaskTest::CALLS << :early"
    runner.run
    assert_equal %i[late early], CALLS
  end

  test "a failure is recorded and reported, rolls its own changes back, stops the run, and runs again once fixed" do
    task "20990101000000", "deploy_task_test_ok", "DeployTaskTest::CALLS << :ok"
    task "20990102000000", "deploy_task_test_broken", "Plan.update_all(name: 'Changed'); raise 'boom'"
    task "20990103000000", "deploy_task_test_after", "DeployTaskTest::CALLS << :after"
    reported = []
    subscriber = Object.new.tap { |sub| sub.define_singleton_method(:report) { |error, **context| reported << [ error, context[:context] ] } }
    Rails.error.subscribe(subscriber)

    error = assert_raises(DeployTask::Runner::Failed) { runner.run }
    assert_match "20990102000000_deploy_task_test_broken failed: RuntimeError: boom", error.message
    assert_equal %i[ok], CALLS, "the tasks after a failure don't run"
    assert_not_includes Plan.pluck(:name), "Changed", "the failed task's changes are rolled back"
    failed = DeployTask.find_by!(version: "20990102000000")
    assert_nil failed.ran_at
    assert_equal "RuntimeError: boom", failed.error
    assert_equal [ [ "boom", { deploy_task: "20990102000000_deploy_task_test_broken" } ] ], reported.map { [ _1.first.message, _1.last.slice(:deploy_task) ] }

    runner.status
    assert_match "20990102000000_deploy_task_test_broken  FAILED", @out.string
    assert_match "20990103000000_deploy_task_test_after  pending", @out.string

    task "20990102000000", "deploy_task_test_broken", "DeployTaskTest::CALLS << :fixed"
    assert_equal 2, runner.run
    assert_equal %i[ok fixed after], CALLS
    assert DeployTask.find_by!(version: "20990102000000").done?
    assert_nil DeployTask.find_by!(version: "20990102000000").error
  ensure
    Rails.error.unsubscribe(subscriber) if subscriber
  end

  test "a task can opt out of the transaction" do
    @dir.join("20990101000000_deploy_task_test_batches.rb").write(<<~RUBY)
      module Tasks
        class DeployTaskTestBatches
          def transaction? = false
          def call = DeployTaskTest::CALLS << ActiveRecord::Base.connection.open_transactions
        end
      end
    RUBY
    task "20990102000000", "deploy_task_test_wrapped", "DeployTaskTest::CALLS << ActiveRecord::Base.connection.open_transactions"
    runner.run
    assert_equal 1, CALLS.last - CALLS.first, "only the default task gets a transaction of its own"
  end

  test "a misnamed file, a file without its class, or a repeated version stops the run" do
    @dir.join("refresh_things.rb").write("")
    assert_raises(ArgumentError) { runner.run }
    @dir.join("refresh_things.rb").delete

    @dir.join("20990101000000_deploy_task_test_nameless.rb").write("module Tasks; end")
    assert_raises(DeployTask::Runner::Failed) { runner.run }
    assert_match "must define Tasks::DeployTaskTestNameless", DeployTask.find_by!(version: "20990101000000").error

    task "20990101000000", "deploy_task_test_twin", "nil"
    assert_raises(ArgumentError) { runner.run }
  end

  test "status lists done, failed and pending tasks, and records whose file is gone" do
    task "20990101000000", "deploy_task_test_done", "nil"
    runner.run
    DeployTask.create!(version: "20980101000000", name: "removed_task", ran_at: Time.current, duration_ms: 3)
    task "20990102000000", "deploy_task_test_waiting", "nil"
    runner.status
    assert_match(/20990101000000_deploy_task_test_done  done \d{4}-\d\d-\d\d \d\d:\d\d UTC \(\d+ ms\)/, @out.string)
    assert_match "20990102000000_deploy_task_test_waiting  pending", @out.string
    assert_match "20980101000000_removed_task  done", @out.string
    assert_match "(its file is gone)", @out.string
  end

  test "a second run at the same time stops at once" do
    other = PG.connect(ActiveRecord::Base.connection.raw_connection.conninfo_hash.compact.reject { |_, value| value == "" })
    assert_equal "t", other.exec("SELECT pg_try_advisory_lock(#{DeployTask::Runner::LOCK_ID})").getvalue(0, 0)
    error = assert_raises(DeployTask::Runner::Failed) { runner.run }
    assert_match "in progress", error.message
  ensure
    other&.exec("SELECT pg_advisory_unlock_all()")
    other&.close
  end

  test "the real tasks are named properly and are safe to run, twice" do
    definitions = DeployTask.definitions
    assert_includes definitions.map(&:label), "20261204030000_refresh_quote_job_values"
    assert_includes definitions.map(&:label), "20261204030100_backfill_template_offsite_links"
    assert_equal definitions.size, DeployTask::Runner.new(out: @out).run
    assert_equal 0, DeployTask::Runner.new(out: @out).run
  end

  test "RefreshQuoteJobValues does nothing without quote jobs" do
    calls = 0
    Job.singleton_class.alias_method(:original_refresh_all_values!, :refresh_all_values!)
    Job.define_singleton_method(:refresh_all_values!) { calls += 1 }
    DeployTask.definitions.find { _1.name == "refresh_quote_job_values" }.build.call
    assert_equal 0, calls
  ensure
    Job.singleton_class.alias_method(:refresh_all_values!, :original_refresh_all_values!)
    Job.singleton_class.remove_method(:original_refresh_all_values!)
  end

  test "BackfillTemplateOffsiteLinks fills in templates' links, idempotently, in every business" do
    templates = [ businesses(:one), businesses(:two) ].map do |business|
      as_business(business) do
        MessageTemplate.create!(name: "Follow-up", subject: "Hello", body: "See https://example.org/deal and www.example.net.").tap { _1.update_columns(offsite_links: []) }
      end
    end
    plain = as_business(businesses(:one)) { MessageTemplate.create!(name: "Plain", subject: "Hi", body: "No links.") }
    task = DeployTask.definitions.find { _1.name == "backfill_template_offsite_links" }.build

    2.times { task.call }
    templates.each do |template|
      assert_equal [ "https://example.org/deal", "www.example.net." ], Tenancy.across_businesses(reason: "test") { template.reload.offsite_links }
    end
    assert_equal [], as_business(businesses(:one)) { plain.reload.offsite_links }
  end
end
