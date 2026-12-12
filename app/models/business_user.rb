# Join model connecting users to businesses with role-based access
#
# @attr [Integer] user_id Foreign key to users
# @attr [Integer] business_id Foreign key to businesses
# @attr [String] role User's role in the business: owner, admin or technician (see ACC-04)
# @attr [Boolean] active Whether the user is active in this business
class BusinessUser < ApplicationRecord
  include TeamProfile # ACC-09

  belongs_to :user
  belongs_to :business
  belongs_to :default_location, class_name: "Location", optional: true # CAT-07

  before_validation { self.uid ||= SecureRandom.base58(BusinessOwned::UID_LENGTH) if new_record? }

  def to_param = uid

  # Validations
  validates :user_id, presence: true, uniqueness: { scope: :business_id }
  validates :business_id, presence: true
  ROLES = %w[owner admin technician].freeze
  CUSTOM = "custom" # ACC-07: a business's own role, in role_id

  validates :role, presence: true, inclusion: { in: ROLES + [ CUSTOM ] }
  validates :role_id, presence: true, if: :custom_role?
  validate :custom_role_in_this_business
  validates :active, inclusion: { in: [ true, false ] }
  validate { errors.add(:default_location, "isn't available") if default_location && default_location.business_id != business_id }

  # A membership never moves between users or businesses.
  attr_readonly :user_id, :business_id

  # A business always keeps at least one active Owner (ACC-02). Checked against the database
  # under a lock on the business row, so concurrent demotions can't both pass.
  before_update :keeps_an_active_owner
  before_destroy :ensure_not_last_owner
  # CLI-07: someone who leaves the team, or whose new role can't follow requests up, stops
  # following them up (recorded in each one's history).
  after_update(if: -> { saved_change_to_active?(from: true, to: false) }) { RequestFollowUp.release!(user, business) }
  after_update(if: -> { active? && (saved_change_to_role? || saved_change_to_role_id?) && !RequestFollowUp.assignable?(self) }) do
    RequestFollowUp.release!(user, business, reason: "role_changed")
  end
  before_destroy(prepend: false) { RequestFollowUp.release!(user, business) unless destroyed_by_association&.active_record == Business }
  # BIL-04: an Owner who leaves may be the billing contact, so Stripe gets a remaining Owner's email.
  after_update_commit(if: -> { saved_change_to_role?(from: "owner") || (owner? && saved_change_to_active?(from: true)) }) do
    UpdateBillingEmailJob.perform_later(business_id) if business.stripe_customer_id
  end

  # #579: the operator console's "over the team limit since" follows who's on the team.
  after_commit(if: -> { previously_new_record? || destroyed? || saved_change_to_active? }) { TeamLimit.sync!(business) unless destroyed_by_association }

  # Scopes
  scope :active, -> { where(active: true) }
  scope :deactivated, -> { where(active: false) }
  scope :owners, -> { where(role: "owner") }
  scope :admins, -> { where(role: "admin") }
  scope :technicians, -> { where(role: "technician") }

  # CAT-07: the locations this member works at.
  def locations = Tenancy.with_business(business) { Location.where(id: LocationMember.where(user_id:).select(:location_id)).ordered.to_a }

  # Their home location: their default while it's active, else the only active location they
  # work at; nil when neither (CAT-07). The location filter starts here.
  def home_location
    Tenancy.with_business(business) do
      active = Location.active.where(id: LocationMember.where(user_id:).select(:location_id)).to_a
      (default_location if default_location&.taking_work?) || (active.first if active.one?)
    end
  end

  # Where documents this member creates start: their home location, else the main location (or
  # the one a smaller plan left active, #622).
  def document_location = home_location || business.working_location

  # Check if user is owner of this business
  def owner?
    role == "owner"
  end

  # Check if user is admin of this business
  def admin?
    role == "admin"
  end

  # Ends access to this business immediately (BusinessContext checks every request). The user
  # and their name on past records stay (finished visits and work entries keep it); reactivate!
  # restores the same role.
  #
  # #583: their open visits are handed over first: to `reassign_to` (another active member), or
  # left without them (a visit nobody else is on then shows under "Not assigned"). Each visit's
  # history records the change and the person now on it is notified (JOB-02); the person
  # leaving isn't, since they have no access by then. One transaction: a refusal (the last Owner)
  # changes nothing. Returns the visits handed over.
  # reason: why, for the operator console ("plan_limit" when a smaller plan's team size did it, #622).
  def deactivate!(by: nil, reassign_to: nil, reason: nil)
    raise ArgumentError, "Reassign to an active member of this business" if reassign_to && !reassignable_to?(reassign_to)

    Tenancy.with_business(business) do
      transaction do
        lock! # before any visit's job (Visit.lock_crew): a booking for them waits, then fails validation
        visits = open_visits
        visits.each do |visit|
          crew = (visit.assignments.map(&:user_id) - [ user_id ]) | [ reassign_to&.user_id ].compact
          visit.reschedule!({ assignee_ids: crew }, by:, notify_client: false)
        end
        update!(active: false, deactivated_at: Time.current, deactivated_reason: reason)
        TestClient.retire_for!(user, business) # #618: their test client goes with them
        visits
      end.tap { stop_timers!(by:) }
    end
  end

  # JOB-11: a timer they left running stops now, since they can't sign in to stop it, rather than
  # running on to the 12-hour limit. After the deactivation commits, so each stop takes the usual
  # quote-then-job locks without holding this membership's.
  def stop_timers!(by:)
    TimeEntry.running.where(user_id:).find_each do |entry|
      TimeTracking.stop!(entry, by:)
    rescue TimeTracking::Refused
      next # stopped meanwhile
    end
  end

  def reactivate! = update!(active: true, deactivated_at: nil, deactivated_reason: nil)

  DEACTIVATED_REASONS = { "plan_limit" => "Over the plan's team size" }.freeze # #622
  def deactivated_reason_label = DEACTIVATED_REASONS[deactivated_reason]

  # #583: the visits not yet done or cancelled that this member is on, soonest first.
  def open_visits
    Tenancy.with_business(business) do
      Visit.open.where(id: VisitAssignment.where(user_id:).select(:visit_id)).includes(:assignments, job: :client).in_order.to_a
    end
  end

  # Who this member's open visits can go to: anyone else active on the team.
  def reassignable_to?(member) = member.is_a?(BusinessUser) && member.business_id == business_id && member.active? && member.id != id

  # Named permissions (ACC-04). Inactive memberships grant nothing; a custom role grants what
  # it lists, never an Owner-only permission (ACC-07).
  def can?(permission)
    return false unless active?
    return Permissions.granted?(role, permission) unless custom_role?

    Permissions::CATALOG.fetch(permission.to_sym) { raise Permissions::UnknownPermission, permission.inspect }
    custom_role_record&.grants?(permission) || false
  end

  def custom_role? = role == CUSTOM

  # The custom role, loaded within this membership's business whatever the current tenant.
  def custom_role_record
    return unless role_id

    @custom_role_record = nil if @custom_role_record && @custom_role_record.id != role_id
    @custom_role_record ||= Role.unscoped.find_by(id: role_id, business_id:)
  end

  # "Owner", "Technician", or the custom role's name.
  def role_name = custom_role? ? custom_role_record&.name.to_s : role.humanize

  # The value role pickers use: "admin", or "role:<uid>" for a custom role.
  def role_choice = custom_role? ? custom_role_record&.choice : role

  # Sets the role from a picker's value. Returns false for one that isn't valid here.
  def assign_role_choice(choice)
    attributes = BusinessUser.role_attributes(choice, business) or return false
    assign_attributes(attributes)
    true
  end

  # { role:, role_id: } for a picker's value in `business`, or nil.
  def self.role_attributes(choice, business)
    choice = choice.to_s
    return { role: choice, role_id: nil } if ROLES.include?(choice)

    uid = choice.delete_prefix("role:")
    role = choice.start_with?("role:") && Role.unscoped.find_by(business_id: business.id, uid:)
    role ? { role: CUSTOM, role_id: role.id } : nil
  end

  # NTF-02: whether this member wants a notification type by email: their choice, else the type's default.
  def email_notification?(kind) = notification_emails.fetch(kind.to_s) { NotificationType.fetch(kind).email_by_default } == true

  # May `self` give `target` the role `new_role` (a picker's value)? Admins manage the team but
  # never Owners. Nobody hands out, or changes the role of someone with, a permission they don't
  # have themselves (a custom "team lead" can't make Admins, or promote themselves).
  # A custom role needs the plan feature (ACC-07); on a plan without it, members keep theirs
  # but nobody new is given one.
  def can_assign_role?(target, new_role)
    new_role = new_role.to_s
    return false unless can?(:manage_team) && target.business_id == business_id
    return false unless covers?(target.permission_set) && covers?(BusinessUser.permissions_for(new_role, business))
    keeping = target.persisted? && new_role == target.role_choice # deactivating or reactivating
    return false unless ROLES.include?(new_role) || ((keeping || custom_roles_allowed?) && BusinessUser.role_attributes(new_role, business))
    return can?(:manage_owners) if target.owner? || new_role == "owner"

    true
  end

  def custom_roles_allowed? = business.entitlements.feature?(:custom_roles)

  # Deactivating or reactivating `target` (their role unchanged). As can_assign_role?, except that
  # anyone who manages the team may do it to a Technician: since Technicians quote requests
  # (QTE-07), a lead without that would otherwise be refused, and removing access isn't granting
  # it (owner, 2026-11-22). Admins and other roles still need covering, as before.
  def can_change_access?(target)
    return true if can?(:manage_team) && target.business_id == business_id && target.role == "technician"

    can_assign_role?(target, target.role_choice)
  end

  # ACC-08: where this member is with the guided tour (product measurement, no personal data).
  # start begins the first run; step moves it on; finish and end close it. Once the first run
  # has ended its outcome stays: taking the tour again from Help only stamps tour_replayed_at,
  # so the measurement is of the first run. Moves outside a run change nothing. `page` is the
  # page load that reports it; `from`, for resume, the one it resumed from.
  def record_tour!(event, stop, page: nil, from: nil)
    now = Time.current
    return resume_tour!(stop, from) if event.to_s == "resume"
    return (update!(tour_replayed_at: now) if event.to_s == "start") if tour_ended_at

    case event.to_s
    when "start" then update!(tour_status: "started", tour_stop: stop)
    when "step" then update!(tour_stop: stop) if tour_status == "started"
    when "finish" then update!(tour_status: "finished", tour_stop: stop, tour_ended_at: now) if tour_status == "started"
    when "end"
      return if page.present? && page == tour_resumed_from # the reloaded page's own end, arriving late

      update!(tour_status: "skipped", tour_stop: stop, tour_ended_at: now) if tour_status.in?(%w[offered started])
    end
  end

  # A reload isn't leaving (owner, 2026-11-24). The page reports "end" as it unloads, as for
  # leaving; the reloaded page then reports "resume" at that stop, from that page load. A first
  # run that ended there moments ago carries on; one still running (its end not in yet) notes the
  # page, so that end is ignored when it comes. Not from the offer, and a replay's resume changes
  # nothing (it never ended the first run).
  def resume_tour!(stop, from)
    return if stop == GuidedTour::OFFER || from.blank?

    if tour_status == "started" && tour_ended_at.nil?
      update!(tour_resumed_from: from)
    elsif tour_status == "skipped" && tour_stop == stop && tour_ended_at&.after?(2.minutes.ago) && !tour_replayed_at&.after?(tour_ended_at)
      update!(tour_status: "started", tour_ended_at: nil, tour_resumed_from: from)
    end
  end

  def tour_offered? = tour_status == "offered"

  # ACC-08 (owner, 2026-11-22): the Owner of a business that existed before the tour, or that
  # someone else created, is offered it once on Home while its setup checklist isn't finished,
  # as its creator is: it's recorded as offered, and the first run counts as for a creator. Not
  # once they've had the tour (offered, taken or skipped) in any business: one offer per person.
  # The caller also checks the checklist isn't complete (hidden and then finished, it's never
  # stamped onboarded).
  def tour_offer_due?
    active? && owner? && tour_status.nil? && business.onboarded_at.nil? && !user.business_users.where.not(tour_status: nil).exists?
  end

  def offer_tour! = update!(tour_status: "offered", tour_offered_at: Time.current)

  # ACC-08: a first-time tip was shown ("seen") or hidden ("dismissed"); the first time is kept.
  def record_tip!(key, event)
    raise ArgumentError, "Unknown tip #{key.inspect}" unless FirstTimeTips::KEYS.include?(key)

    field = { "seen" => "seen_at", "dismissed" => "dismissed_at" }.fetch(event.to_s)
    with_lock do
      entry = tips.fetch(key, {})
      update_columns(tips: tips.merge(key => { field => Time.current.iso8601 }.merge(entry))) unless entry.key?(field)
    end
  end

  # The permissions this membership's role grants (ignoring whether it's active).
  def permission_set = custom_role? ? Array(custom_role_record&.permissions).map(&:to_sym) : Permissions::ROLES.fetch(role, [])

  # The permissions a picker's value would grant in `business` (nil for an unknown value).
  def self.permissions_for(choice, business)
    choice = choice.to_s
    return Permissions::ROLES[choice] if ROLES.include?(choice)

    role = choice.start_with?("role:") && Role.unscoped.find_by(business_id: business.id, uid: choice.delete_prefix("role:"))
    role ? role.permissions.map(&:to_sym) : nil
  end

  private def covers?(permissions) = !permissions.nil? && permissions.all? { can?(_1) }

  def last_active_owner?
    owner? && active? && business.business_users.active.owners.where.not(id:).none?
  end

  private

  def custom_role_in_this_business
    errors.add(:role, "isn't available") if role_id && custom_role_record.nil?
  end

  LAST_OWNER_MESSAGE = "is the last owner. Make someone else an owner first".freeze

  # Was this membership an active Owner in the database (ignoring unsaved changes)?
  def persisted_active_owner? = attribute_in_database(:role) == "owner" && attribute_in_database(:active)

  def other_active_owner_exists?
    Business.lock.find(business_id) # serialise owner changes per business
    business.business_users.active.owners.where.not(id:).exists?
  end

  def keeps_an_active_owner
    return unless persisted_active_owner? && !(owner? && active?)
    return if other_active_owner_exists?

    errors.add(:base, "#{user.full_name} #{LAST_OWNER_MESSAGE}")
    throw :abort
  end

  def ensure_not_last_owner
    return if destroyed_by_association&.active_record == Business # the business itself is being deleted
    return unless persisted_active_owner?
    return if other_active_owner_exists?

    errors.add(:base, "#{user.full_name} #{LAST_OWNER_MESSAGE}")
    throw :abort
  end
end
