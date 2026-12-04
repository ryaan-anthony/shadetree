require "test_helper"
require "rake"

# ADR 0033: bin/rails deploy_tasks:run exits non-zero on a failed task, so the Deploy run fails visibly.
class DeployTasksTaskTest < ActiveSupport::TestCase
  setup do
    Rails.application.load_tasks unless Rake::Task.task_defined?("deploy_tasks:run")
    @dir = Pathname(Dir.mktmpdir("deploy-tasks"))
    dir = @dir
    DeployTask::Runner.singleton_class.alias_method(:original_new, :new)
    DeployTask::Runner.define_singleton_method(:new) { |**| original_new(directory: dir, out: $stdout) }
  end

  teardown do
    DeployTask::Runner.singleton_class.alias_method(:new, :original_new)
    DeployTask::Runner.singleton_class.remove_method(:original_new)
    FileUtils.rm_rf(@dir)
  end

  def write_task(body)
    @dir.join("20990101000000_deploy_tasks_task_test_one.rb").write("module Tasks; class DeployTasksTaskTestOne; def call = (#{body}); end; end")
  end

  def invoke(name)
    out = StringIO.new
    $stdout, old = out, $stdout
    Rake::Task[name].reenable
    Rake::Task[name].invoke
    out.string
  ensure
    $stdout = old
  end

  test "run runs the pending tasks and status lists them" do
    write_task "nil"
    assert_match "pending", invoke("deploy_tasks:status")
    assert_match "Ran 20990101000000_deploy_tasks_task_test_one", invoke("deploy_tasks:run")
    assert_match "20990101000000_deploy_tasks_task_test_one  done", invoke("deploy_tasks:status")
  end

  test "a failed task exits non-zero with what failed" do
    write_task "raise ArgumentError, 'bad data'"
    error = assert_raises(SystemExit) { capture_io { invoke("deploy_tasks:run") } }
    assert_not error.success?
    assert_match "bad data", DeployTask.find_by!(version: "20990101000000").error
  end
end
