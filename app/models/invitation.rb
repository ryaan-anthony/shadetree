# An invitation to join a business with a role (ACC-03). Sent by email and also shareable as a
# link; expires after 7 days, can be resent (new expiry, same link) or revoked.
class Invitation < ApplicationRecord
  include BusinessOwned

  LIFETIME = 7.days
  TOKEN_LENGTH = 32
  BASE58 = "123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz".freeze

  belongs_to :invited_by, class_name: "User", optional: true # nil once that user deletes their account
  belongs_to :accepted_by, class_name: "User", optional: true

  normalizes :email, with: ->(email) { email.to_s.strip.downcase }

  validates :email, presence: true, format: { with: URI::MailTo::EMAIL_REGEXP }
  belongs_to_business_record :custom_role, class_name: "Role", foreign_key: :role_id, optional: true # ACC-07

  validates :role, inclusion: { in: BusinessUser::ROLES + [ BusinessUser::CUSTOM ] }
  validates :custom_role, presence: true, if: -> { role == BusinessUser::CUSTOM }
  validates :invited_by, presence: true, on: :create
  validate :not_already_a_member, on: :create
  validate :not_already_invited, on: :create
  validate :within_team_limit, on: :create

  before_validation do
    if new_record?
      self.secret ||= SecureRandom.hex(32)
      self.token_digest ||= self.class.digest(token)
      self.expires_at ||= LIFETIME.from_now
    end
  end

  # #579: pending invitations take places on the team (the console's "over the limit since").
  after_commit(if: -> { previously_new_record? || saved_change_to_accepted_at? || saved_change_to_revoked_at? || saved_change_to_expires_at? }) do
    TeamLimit.sync!(business) unless destroyed?
  end

  scope :pending, -> { where(accepted_at: nil, revoked_at: nil).where("expires_at > ?", Time.current) }
  scope :expired, -> { where(accepted_at: nil, revoked_at: nil).where("expires_at <= ?", Time.current) }

  def self.digest(token) = OpenSSL::Digest::SHA256.hexdigest(token)

  # The one cross-business lookup for invitations; malformed tokens never reach the database.
  def self.find_by_token(token)
    return nil unless token.is_a?(String) && token.match?(/\A[1-9A-HJ-NP-Za-km-z]{#{TOKEN_LENGTH}}\z/o)

    Tenancy.across_businesses(reason: "invitation lookup") { includes(:business, :invited_by).find_by(token_digest: digest(token)) }
  end

  def token
    number = OpenSSL::HMAC.hexdigest("SHA256", Rails.application.secret_key_base, "invitation:#{secret}").to_i(16)
    output = +""
    while number.positive?
      number, remainder = number.divmod(58)
      output << BASE58[remainder]
    end
    output.reverse.rjust(TOKEN_LENGTH, "1").first(TOKEN_LENGTH)
  end

  def status
    return :accepted if accepted_at
    return :revoked if revoked_at
    return :expired if expires_at.past?

    :pending
  end

  def pending? = status == :pending

  # The mail job carries plain ids and loads the invitation inside its business (BusinessOwned
  # queries need one), since mail delivery jobs don't restore tenancy themselves.
  def deliver!
    enqueue_invite
    update!(last_sent_at: Time.current)
  end

  class TeamFull < StandardError; end
  class SentRecently < StandardError; end
  class NotResendable < StandardError; end

  # One email per invitation every few minutes, so repeated presses (or a double-click) can't
  # fill the invitee's inbox (#510). Counted from the last send, the first one included.
  RESEND_WAIT = 5.minutes

  def sent_recently? = last_sent_at.present? && last_sent_at > RESEND_WAIT.ago

  # An expired invitation counts again once resent, so the plan's team size is checked (BIL-01).
  # Accepted and revoked ones can't be resent. The wait is checked and the send recorded under a
  # lock, so two presses at once send one email; the email is queued once that has committed (the
  # job queue is another database, so it would otherwise read the old expiry).
  # The business is locked first (the order accept, reactivation and a downgrade use, #579), so the
  # last place can't be taken twice.
  def resend!
    transaction do
      entitlements = Entitlements.for(Business.lock.find(business_id))
      lock!
      raise NotResendable unless status.in?(%i[pending expired])
      raise TeamFull, entitlements.team_limit_message if status == :expired && !entitlements.within?(:team_members)
      raise SentRecently if sent_recently?

      update!(expires_at: LIFETIME.from_now, last_sent_at: Time.current)
    end
    enqueue_invite
  end

  def revoke! = update!(revoked_at: Time.current)

  def for?(user) = user.email.casecmp?(email)

  class NotAcceptable < StandardError; end
  # #579: the plan has no place for them (after a downgrade, or another place taken meanwhile).
  class NoSeats < NotAcceptable; end

  # Joins the user to the business with the invited role. Reactivates a deactivated member.
  # Takes the business's lock first (the order a downgrade and reactivation use), then re-reads
  # the invitation under its own, so a revoke that commits first wins, and the plan's team size
  # is checked against what's committed: this invitation already holds a place, so it fits
  # unless the team is over (#579).
  def accept!(user)
    raise NotAcceptable, "This invitation is for #{email}" unless for?(user)

    Tenancy.with_business(business) do
      transaction do
        locked = Business.lock.find(business_id) # as committed now: a plan or limit changed meanwhile counts
        entitlements = Entitlements.for(locked)
        lock!
        raise NotAcceptable, "This invitation is no longer valid" unless pending?

        membership = BusinessUser.find_or_initialize_by(business:, user:)
        if (membership.new_record? || !membership.active?) && !entitlements.within?(:team_members, adding: 0)
          raise NoSeats, "#{locked.name} has no free seats on its plan. Ask the owner."
        end
        # ACC-07: on a plan without custom roles, nobody new gets one: the invitation's becomes Technician.
        granted = role == BusinessUser::CUSTOM && !entitlements.feature?(:custom_roles) ? { role: "technician", role_id: nil } : { role:, role_id: }
        membership.assign_attributes(**granted, active: true, deactivated_at: nil) if membership.new_record? || !membership.active?
        membership.save!
        update!(accepted_at: Time.current, accepted_by: user)
        RoleEvent.record!(membership.custom_role_record, "assigned", by: user, member_id: user.id) if membership.custom_role? && membership.saved_change_to_role_id?
        membership
      end.tap { notify_accepted(user, _1) }
    end
  end

  # "Technician", or the custom role's name (ACC-07).
  # Read across businesses: the invitation page has no current business.
  def role_name = role == BusinessUser::CUSTOM ? Role.unscoped.find_by(id: role_id, business_id:)&.name.to_s : role.humanize

  private

  def enqueue_invite = InvitationMailer.with(invitation_id: id, business_id:).invite.deliver_later

  # BIL-01: the plan's team size counts active members and pending invitations. Checked against the
  # business locked inside the save's transaction (#579), so an invitation and a reactivation or
  # accept can't both take the last place.
  def within_team_limit
    return if business.nil?

    entitlements = Entitlements.for(business.persisted? ? Business.lock.find(business_id) : business)
    return if entitlements.within?(:team_members)

    errors.add(:base, entitlements.team_limit_message)
  end

  # NTF-02: the people who manage the team hear that someone joined (deliver never raises).
  # #588 (R3-53): the role they have now by its name ("Estimator", not "Custom").
  def notify_accepted(user, membership)
    NotificationType.deliver("invitation_accepted", business:, subject: self, actor: user,
                             title: "#{user.full_name} joined as #{membership.role_name.presence || role_name}", path: Rails.application.routes.url_helpers.admin_team_path)
  end

  def not_already_a_member
    member = business&.business_users&.joins(:user)&.find_by("lower(users.email) = ?", email)
    return unless member

    errors.add(:email, member.active? ? "already belongs to a member of this business" :
                                        "belongs to a deactivated member. Reactivate them on the team page instead")
  end

  # Matches the database's uniqueness rule: any invitation not accepted or revoked, expired or not.
  def not_already_invited
    return unless business && Invitation.where(business:, email:, accepted_at: nil, revoked_at: nil).exists?

    errors.add(:email, "already has an invitation. Resend or revoke it from the team page")
  end
end
