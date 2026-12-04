# After-deploy tasks (ADR 0033, db/tasks): data changes that go through application code run after
# the release is serving (bin/rails deploy_tasks:run), never in a migration. This records which ran,
# when and how long they took, and the error of the last failed attempt.
class CreateDeployTasks < ActiveRecord::Migration[8.1]
  def change
    create_table :deploy_tasks do |t|
      t.string :version, null: false
      t.string :name, null: false
      t.datetime :ran_at
      t.integer :duration_ms
      t.text :error
      t.timestamps
      t.index :version, unique: true
    end
  end
end
