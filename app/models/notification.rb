# NTF-02: one team member's copy of something that happened ("Maria approved Q-0042"), shown in
# the notification center in the business it happened in. Raised through
# NotificationType.deliver, which also sends the email when the member wants one.
class Notification < ApplicationRecord
  include BusinessOwned

  RETENTION = 90.days
  LIST_SIZE = 100

  belongs_to :user
  belongs_to :actor, class_name: "User", optional: true
  belongs_to :subject, polymorphic: true, optional: true

  validates :kind, inclusion: { in: ->(_) { NotificationType.kinds } }
  validates :title, presence: true, length: { maximum: 200 }
  validates :body, length: { maximum: 300 }
  validates :path, presence: true, format: { with: %r{\A/admin(/[^\s\\]*)?\z} } # only a page in the staff app (it is redirected to)

  normalizes :title, with: ->(title) { title.to_s.squish.truncate(200) } # names can be long
  normalizes :body, with: ->(body) { body.to_s.squish.truncate(300).presence }

  scope :for_user, ->(user) { where(user:) }
  scope :unread, -> { where(read_at: nil) }
  scope :recent, -> { order(created_at: :desc, id: :desc) }

  # #588 (E-MAIL-32): a scheduling notice (a visit or a request's site visit or call) that's the
  # same as the person's most recent notice about the same record, within REPEAT_WINDOW, is a
  # repeat: a form saved twice, or a change that leaves what they're told the same. It isn't shown
  # or emailed again. Only the latest counts: assigned, taken off, then assigned again is three
  # notices, so the newest always says where they stand.
  REPEAT_WINDOW = 10.minutes
  REPEAT_KINDS = %w[visit_assigned visit_changed request_assigned request_changed].freeze

  def self.repeat?(user, kind, attributes)
    return false unless REPEAT_KINDS.include?(kind) && (subject = attributes[:subject])

    probe = new(title: attributes[:title], body: attributes[:body]) # normalized as they'd be saved
    last = where(user:, subject_type: subject.class.polymorphic_name, subject_id: subject.id)
             .where(created_at: REPEAT_WINDOW.ago..).order(created_at: :desc, id: :desc).first
    last.present? && last.kind == kind && last.title == probe.title && last.body == probe.body
  end

  def read? = read_at.present?
  def type = NotificationType.fetch(kind)

  def mark_read! = (update_columns(read_at: Time.current) unless read?)

  # Older notifications go; a daily job runs this (config/recurring.yml).
  def self.prune!(before: RETENTION.ago)
    Tenancy.across_businesses(reason: "pruning old notifications") { where(created_at: ...before).in_batches(of: 1_000).delete_all }
  end
end
