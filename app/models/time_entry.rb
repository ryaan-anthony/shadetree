# JOB-11: one stretch of someone's time on client work: a visit, and so its job. A timer (running
# while stopped_at is empty) or typed. Changes go through TimeTracking, which keeps each change's
# previous values (TimeEntryChange) and writes the hours to JOB-09's work log. An entry taken out
# is kept (removed_at) with its history. Stored in UTC, shown in the visit's location zone.
class TimeEntry < ApplicationRecord
  include BusinessOwned

  SOURCES = %w[timer typed].freeze
  MAX_LENGTH = 24.hours # a typed entry; a timer stops itself at 12 hours (TimeTracking)

  belongs_to :user
  belongs_to_business_record :job
  belongs_to_business_record :visit
  belongs_to_business_record :job_line_item, optional: true
  belongs_to :created_by, class_name: "User", optional: true
  has_many :changes_made, -> { order(:created_at, :id) }, class_name: "TimeEntryChange", inverse_of: :time_entry, dependent: :delete_all

  scope :kept, -> { where(removed_at: nil) }
  scope :running, -> { kept.where(stopped_at: nil) }
  scope :stopped, -> { kept.where.not(stopped_at: nil) }

  validates :source, inclusion: { in: SOURCES }
  validates :started_at, presence: true
  validate :times_in_order
  validate :line_on_the_job

  def running? = stopped_at.nil? && removed_at.nil?
  def removed? = removed_at.present?

  # Seconds so far (a running timer counts up to now).
  def seconds(now = Time.current) = ((stopped_at || now) - started_at).to_i.clamp(0, nil)

  def time_zone = visit.time_zone

  private

  def times_in_order
    return unless started_at

    errors.add(:base, "It can't start in the future.") if started_at > 5.minutes.from_now
    return unless stopped_at

    errors.add(:base, "It has to stop after it starts.") if stopped_at < started_at
    errors.add(:base, "One entry can be at most 24 hours. Split longer work into days.") if stopped_at - started_at > MAX_LENGTH
    errors.add(:base, "It can't stop in the future.") if stopped_at > 5.minutes.from_now
  end

  def line_on_the_job
    errors.add(:job_line_item, "isn't on this job") if job_line_item && job_line_item.job_id != job_id
    errors.add(:visit, "isn't on this job") if visit && visit.job_id != job_id
  end
end
