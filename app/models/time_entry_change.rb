# JOB-11: one change to a time entry: who made it, when, and the values it had before (empty for
# the entry being added). Only ever added.
class TimeEntryChange < ApplicationRecord
  include BusinessOwned

  ACTIONS = %w[added started stopped edited removed].freeze
  LABELS = { "added" => "Added", "started" => "Started", "stopped" => "Stopped", "edited" => "Changed", "removed" => "Removed" }.freeze

  belongs_to :time_entry, inverse_of: :changes_made
  belongs_to :user, optional: true # who made the change; empty for the 12-hour stop

  validates :action, inclusion: { in: ACTIONS }

  before_validation { self.business ||= time_entry&.business }

  def label = LABELS.fetch(action)
  def previous? = previous_started_at.present?
  def readonly? = persisted?
end
