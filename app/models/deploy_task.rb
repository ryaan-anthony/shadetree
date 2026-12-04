# An after-deploy task (ADR 0033): a one-off data change that goes through application code, kept
# in db/tasks as <version>_<name>.rb and run once on each environment after the release is serving
# (bin/rails deploy_tasks:run, which the Deploy workflow runs). A record here means its version ran
# (ran_at) or last failed (error). Not business data: one list per database.
#
#   db/tasks/20261204030000_refresh_quote_job_values.rb
#     module Tasks
#       class RefreshQuoteJobValues
#         def call = ...   # idempotent, and a no-op on an empty database
#       end
#     end
#
# Migrations change the schema only (AGENTS.md, Migrations; script/check_migrations).
class DeployTask < ApplicationRecord
  DIRECTORY = Rails.root.join("db/tasks")
  FILE = /\A(?<version>\d{14})_(?<name>[a-z][a-z0-9_]*)\.rb\z/

  # One file in db/tasks.
  Definition = Data.define(:version, :name, :path) do
    def class_name = "Tasks::#{name.camelize}"
    def label = "#{version}_#{name}"

    # Loads the file (again, so a fixed file is picked up by the next run) and builds its task.
    def build
      load path.to_s
      klass = Tasks.const_get(name.camelize, false) if defined?(::Tasks) && Tasks.const_defined?(name.camelize, false)
      raise NameError, "#{path.basename} must define #{class_name}" unless klass.is_a?(Class)

      klass.new
    end
  end

  validates :version, presence: true, uniqueness: true
  validates :name, presence: true

  scope :done, -> { where.not(ran_at: nil) }

  def done? = ran_at.present?

  # Every task in the directory, oldest first. A file that doesn't follow the naming, or a version
  # used twice, stops everything: it would otherwise be skipped without anyone noticing.
  def self.definitions(directory = DIRECTORY)
    directory = Pathname(directory)
    return [] unless directory.directory?

    found = directory.children.select { _1.extname == ".rb" }.map do |path|
      match = FILE.match(path.basename.to_s) or raise ArgumentError, "#{path.basename}: after-deploy task files are named <14-digit timestamp>_<name>.rb"
      Definition.new(version: match[:version], name: match[:name], path:)
    end
    duplicate = found.group_by(&:version).find { |_, same| same.size > 1 }
    raise ArgumentError, "two after-deploy tasks share the version #{duplicate.first}" if duplicate

    found.sort_by(&:version)
  end

  def self.pending(directory = DIRECTORY)
    ran = done.pluck(:version).to_set
    definitions(directory).reject { ran.include?(_1.version) }
  end
end
