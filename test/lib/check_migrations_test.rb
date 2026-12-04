require "test_helper"
require "open3"

# AGENTS.md, Migrations: CI's Lint job fails a migration that uses application code (script/check_migrations).
class CheckMigrationsTest < ActiveSupport::TestCase
  SCRIPT = Rails.root.join("script/check_migrations").to_s

  # Plain output (in Actions it prints ::error annotations instead).
  def check(*files) = Open3.capture2e({ "GITHUB_ACTIONS" => nil }, RbConfig.ruby, SCRIPT, *files)

  def migration(source)
    file = Tempfile.new([ "20990101000000_example", ".rb" ])
    file.write(source)
    file.close
    file
  end

  test "the migrations in db/migrate pass" do
    out, status = check
    assert status.success?, out
    assert_match "none uses application code", out
  end

  test "a model, a constant of the app, constantize or Rails.application fails, with the line" do
    file = migration(<<~RUBY)
      class Bad < ActiveRecord::Migration[8.1]
        def up
          Job.refresh_all_values!
          execute "UPDATE plans SET name = name -- Plan, in a string, is fine"
          ::MessageTemplate.offsite_links("x")
          "Business".constantize
          Rails.application.config.x
        end
      end
    RUBY
    out, status = check(file.path)
    assert_not status.success?
    assert_match ":3: Job is application code", out
    assert_match ":5: MessageTemplate is application code", out
    assert_match ":6: .constantize", out
    assert_match ":7: Rails.application", out
    assert_no_match ":4:", out
  end

  test "::Name beside a local class of that name, const_get and descendants fail" do
    file = migration(<<~RUBY)
      class Sneaky < ActiveRecord::Migration[8.1]
        class Job < ActiveRecord::Base
          self.table_name = "jobs"
        end

        def up
          ::Job.refresh_all_values!
          Object.const_get(:Job)
          ActiveRecord::Base.descendants.each(&:reset_column_information)
          execute <<~SQL
            UPDATE jobs SET total_cents = \#{Quote.count}
          SQL
        end
      end
    RUBY
    out, status = check(file.path)
    assert_not status.success?
    assert_match ":7: Job is application code", out
    assert_match ":8: .const_get", out
    assert_match ":9: .descendants", out
    assert_match ":11: Quote is application code", out, "interpolation inside heredoc SQL is code"
  end

  test "constants the migration assigns itself pass, even when the app has one of that name" do
    file = migration(<<~RUBY)
      class Batches < ActiveRecord::Migration[8.1]
        Plan = "plans".freeze
        BATCH = 1_000

        def up
          execute "UPDATE \#{Plan} SET name = name WHERE id < \#{BATCH}"
        end
      end
    RUBY
    out, status = check(file.path)
    assert status.success?, out
  end

  test "comments, migration helpers, SQL and a throwaway model of the migration's own pass" do
    file = migration(<<~RUBY)
      # Job and MessageTemplate are named in this comment only.
      class AddThing < ActiveRecord::Migration[8.1]
        class Template < ActiveRecord::Base
          self.table_name = "message_templates"
        end
        KINDS = %w[a b].freeze

        def up
          add_column :jobs, :thing, :string
          execute "UPDATE jobs SET thing = 'x'"
          Template.reset_column_information
          raise ActiveRecord::IrreversibleMigration if KINDS.empty?
        end
      end
    RUBY
    out, status = check(file.path)
    assert status.success?, out
  end
end
