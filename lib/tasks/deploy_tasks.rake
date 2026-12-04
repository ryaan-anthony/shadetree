# After-deploy tasks (ADR 0033, db/tasks): one-off data changes through application code, run once
# per environment after the release is serving. The Deploy workflow runs deploy_tasks:run after
# `kamal deploy`; on a server: kamal app exec -d <environment> --reuse "bin/rails deploy_tasks:status"
# (docs/runbooks/operations.md, After-deploy tasks).
namespace :deploy_tasks do
  desc "Run the after-deploy tasks in db/tasks that have not run yet, oldest first; stops at the first failure"
  task run: :environment do
    DeployTask::Runner.new.run
  rescue DeployTask::Runner::Failed => e
    abort e.message
  end

  desc "List the after-deploy tasks in db/tasks: done, failed or pending"
  task status: :environment do
    DeployTask::Runner.new.status
  end
end
