# User accounts for business owners, staff, and customers.
#
# The User model represents all user accounts in the Shadetree platform,
# including business owners, staff members, and customers. Users can be
# associated with businesses and have various roles within the system.
#
# @attr [String] email User email (required, unique)
# @attr [String] encrypted_password Encrypted password (required)
# @attr [String] first_name First name
# @attr [String] last_name Last name
# @attr [String] reset_password_token Password reset token
# @attr [DateTime] reset_password_sent_at Password reset timestamp
# @attr [DateTime] remember_created_at Remember me timestamp
class User < ApplicationRecord
  # ACC-01: unconfirmed users may sign in (config.allow_unconfirmed_access_for = nil) but can't
  # send to clients; repeated failures lock the account (lockable, unlock by email or time).
  devise :database_authenticatable, :registerable,
         :recoverable, :rememberable, :validatable, :confirmable, :lockable,
         :omniauthable, omniauth_providers: [ :google_oauth2 ] # ACC-10, on only with GoogleSignIn.enabled?

  # Sign-up form checkbox; stored as terms_accepted_at with the Terms and Privacy versions it
  # covered (MKT-03).
  attribute :terms_of_service, :boolean
  validates :terms_of_service, acceptance: { message: :accept_to_sign_up, allow_nil: false }, on: :create, if: :new_record_from_sign_up?
  before_create { accept_legal_terms!(save: false) if terms_of_service }
  after_create { log_legal_acceptance! if terms_of_service && legal_acceptance_context }

  # Launch spec 4.1: the request the acceptance came from ({ via:, ip_address:, user_agent: },
  # LegalAcceptance.context), logged in legal_acceptances.
  attr_accessor :legal_acceptance_context
  has_many :legal_acceptances, dependent: :delete_all

  # Records acceptance of the Terms and Privacy versions in force now.
  def accept_legal_terms!(save: true, context: nil)
    versions = LegalDocument.current_versions
    assign_attributes(terms_accepted_at: Time.current, terms_version: versions["terms"], privacy_version: versions["privacy"])
    self.legal_acceptance_context = context if context
    return unless save

    transaction do
      save!(validate: false)
      log_legal_acceptance! if legal_acceptance_context
    end
  end

  def log_legal_acceptance!
    LegalAcceptance.create!(user_id: id, terms_version:, privacy_version:, accepted_at: terms_accepted_at, **legal_acceptance_context.slice(:via, :ip_address, :user_agent))
  end

  # Documents with a material change since this person accepted (MKT-03).
  def legal_documents_to_accept = LegalDocument.needing_acceptance(self)

  before_update :restart_confirmation, if: :replacing_unconfirmed_email? # #485

  # Sign in with Google (ACC-10) ----------------------------------------------------------------

  # A password the person chose (reset by email included); a Google-only account has a random one.
  before_save -> { self.password_set = true }, if: -> { will_save_change_to_encrypted_password? && !@random_password }

  def google_linked? = google_uid.present?

  # Gives the account a password nobody knows (a Google-only account, or one being taken back).
  def assign_random_password
    @random_password = true
    self.password = SecureRandom.base58(32)
    self.password_set = false
  end

  # Links this Google account. A never-confirmed account was never proven to belong to anyone, so
  # its password and sessions go first (whoever created it keeps no way in) and it's confirmed:
  # Google vouches for the address. The person is emailed that Google sign-in was added.
  def link_google!(identity)
    transaction do
      unless confirmed?
        assign_random_password
        self.unconfirmed_email = nil
        skip_confirmation!
        save!(validate: false)
        sign_out_everywhere!
      end
      update_columns(google_uid: identity.uid, google_linked_at: Time.current, updated_at: Time.current)
    end
    AccountMailer.with(user: self).google_linked.deliver_later
  end

  def unlink_google! = update_columns(google_uid: nil, google_linked_at: nil, updated_at: Time.current)

  # A Google-only account choosing its own password (or a reset by email, which Devise does).
  def set_own_password(password, confirmation)
    self.password = password
    self.password_confirmation = confirmation
    save
  end
  after_update_commit :send_new_confirmation

  # #617: the "Stop these tips" link in the trial's tips emails: signed, no expiry (a link in an
  # old email still works), for this person only. It never signs anyone in.
  TIPS_PURPOSE = :trial_tips
  def trial_tips_token = signed_id(purpose: TIPS_PURPOSE)
  def self.find_by_trial_tips_token(token) = find_signed(token.to_s, purpose: TIPS_PURPOSE)

  # Relationships. Accounts aren't destroyed (delete_account! anonymizes them), so these
  # dependents only matter for a user removed outright, e.g. in the console.
  has_many :owned_businesses, class_name: "Business", foreign_key: "owner_id", dependent: :destroy
  has_many :business_users, dependent: :destroy
  has_many :user_sessions, dependent: :delete_all
  has_many :businesses, through: :business_users

  # Validations
  validates :email, presence: true, uniqueness: true
  validates :first_name, presence: true, if: :new_record_from_sign_up?
  validates :first_name, :last_name, length: { maximum: 100 }
  # PLT-24 (#604): this person's own language; nil means they follow their business's.
  validates :locale, inclusion: { in: ->(_) { I18n.available_locales.map(&:to_s) } }, allow_nil: true

  attr_accessor :new_record_from_sign_up
  alias new_record_from_sign_up? new_record_from_sign_up

  # Instance methods

  # Account deletion (ACC-06) -------------------------------------------------------------------

  FORMER_MEMBER = "Former member"
  DELETED_EMAIL_DOMAIN = "deleted.invalid"
  # A business with any of these is someone's work, so its only Owner can't just walk away.
  BUSINESS_RECORDS = %w[Client ServiceRequest Quote Job Invoice].freeze

  def deleted? = deleted_at.present?

  # A deleted account can't sign in (Devise asks this on every request).
  def active_for_authentication? = super && !deleted?

  # #647: a locked account says so ("Too many attempts…"), though Devise's paranoid mode would say
  # "Invalid email or password". An unknown address that fails as often gets the same words
  # (SignInFailure), so the message still doesn't tell whether an account exists.
  def unauthenticated_message = access_locked? ? :locked : super

  # Businesses this person is the only active Owner of, that others depend on: other active
  # members, or any clients, requests, quotes, jobs or invoices. Deletion waits until another
  # member is made an Owner (or Shadetree closes the business).
  def businesses_blocking_deletion
    sole_owner_memberships.filter_map { |membership| membership.business if business_in_use?(membership.business) }
  end

  # Removes everything personal and ends every membership; the row stays so records it made
  # still point somewhere ("Former member"). Empty businesses it alone owned are closed.
  # Returns false (deleting nothing) if a business blocks it.
  def delete_account!
    transaction do
      # The same lock role changes take (BusinessUser), so two Owners deleting at once, or one
      # deleting while the other is demoted, can't leave a business with no Owner.
      Business.lock.where(id: business_users.active.owners.select(:business_id)).order(:id).load
      lock!
      return false if deleted? || businesses_blocking_deletion.any?

      sole_owner_memberships.each { |membership| close_empty_business(membership.business) }
      # BIL-04: businesses that carry on with other Owners get one of them as Stripe's billing email.
      handed_over = business_users.active.owners.joins(:business).where.not(businesses: { stripe_customer_id: nil })
                                  .where.not(business_id: sole_owner_memberships.map(&:business_id)).pluck(:business_id)
      ActiveRecord.after_all_transactions_commit { handed_over.each { UpdateBillingEmailJob.perform_later(_1) } } if handed_over.any?
      scrub_names_left_elsewhere
      TeamProfile.erase_for!(self) # ACC-09: photo, title, bio and work phone, in every business
      business_users.active.includes(:business).each { TestClient.retire_for!(self, _1.business) } # #618
      business_users.active.update_all(active: false, deactivated_at: Time.current, updated_at: Time.current)
      user_sessions.delete_all
      update_columns(email: deleted_email, unconfirmed_email: nil, first_name: nil, last_name: nil,
                     encrypted_password: Devise::Encryptor.digest(self.class, SecureRandom.base58(32)), session_token: SecureRandom.base58(24),
                     reset_password_token: nil, reset_password_sent_at: nil, confirmation_token: nil, unlock_token: nil, locked_at: nil,
                     remember_created_at: nil, last_business_id: nil, google_uid: nil, google_linked_at: nil, # ACC-10
                     deleted_at: Time.current, updated_at: Time.current)
    end
    true
  end

  # Devise stores this in the session and the remember-me cookie. Mixing in session_token means
  # rotating it signs the user out everywhere (sign_out_everywhere!).
  def authenticatable_salt
    "#{super}#{session_token}"
  end

  # Set while one browser is signed out because it was ended from another (#403): Devise's
  # sign-out then deletes just its remember-me cookie, instead of ending remember-me everywhere.
  attr_accessor :forget_this_browser_only

  def forget_me!
    super unless forget_this_browser_only
  end

  # Ends every other browser's session (ACC-06 lists them); `except` is the one to keep.
  def sign_out_everywhere!(except: nil)
    user_sessions.active.where.not(id: except&.id).update_all(revoked_at: Time.current)
    update_columns(session_token: SecureRandom.base58(24), remember_created_at: nil)
  end

  # Unconfirmed users can work but not send to clients (ACC-01).
  # Devise's emails go out in the background (NTF-01): a slow mail server can't stall sign-up.
  def send_devise_notification(notification, *)
    devise_mailer.send(notification, self, *).deliver_later
  end

  def can_send_to_clients? = confirmed?

  # The address the next confirmation link goes to: a new one waiting to be confirmed, if any (#485).
  def email_to_confirm = pending_reconfirmation? ? unconfirmed_email : email

  def full_name
    return FORMER_MEMBER if deleted?
    return email if first_name.blank? && last_name.blank?
    [ first_name, last_name ].compact.join(" ")
  end

  def has_business?
    business_users.active.any?
  end

  def is_business_owner?
    owned_businesses.any? || business_users.owners.any?
  end

  def owner_of?(business)
    business_users.where(business: business, role: "owner").exists? ||
      owned_businesses.include?(business)
  end

  def member_of?(business)
    business_users.where(business: business).active.exists?
  end

  def role_in(business)
    business_users.find_by(business: business)&.role
  end

  private

  # An address that was never confirmed is often a typo (#485), and may be a stranger's: a new one
  # replaces it straight away (so it can't sign in or reset the password) and gets a fresh link;
  # the old link stops working. Confirmed addresses are reconfirmed as usual (ACC-06). Devise's
  # own confirm sets confirmed_at in the same save, so it isn't caught here.
  def postpone_email_change? = confirmed? && super

  def replacing_unconfirmed_email? = confirmed_at.nil? && will_save_change_to_email?

  def restart_confirmation
    self.unconfirmed_email = nil
    self.confirmation_token = nil
    generate_confirmation_token
    @send_new_confirmation = true
  end

  def send_new_confirmation
    return unless @send_new_confirmation

    @send_new_confirmation = false
    send_confirmation_instructions
  end

  def sole_owner_memberships
    business_users.active.owners.includes(:business).select { |membership| membership.last_active_owner? }
  end

  def deleted_email = "deleted-user-#{id}@#{DELETED_EMAIL_DOMAIN}"

  # Nobody else is in it and it has no records: closed, without its contact details (often the
  # owner's own), logo, or pending invitations, and with its subscription cancelled.
  def close_empty_business(business)
    Tenancy.with_business(business) do
      Invitation.pending.update_all(revoked_at: Time.current)
      business.logo.purge_later if business.logo.attached?
      # A closed business is no longer suspended (OPS-04), so it can't be "reactivated" by mistake.
      business.update_columns(active: false, suspended_at: nil, suspension_reason: nil, email: nil, phone: nil, address_line1: nil, address_line2: nil, city: nil,
                              region: nil, postal_code: nil, updated_at: Time.current)
      # CAT-07: its locations' details too, and a main location named after the city.
      Location.update_all(email: nil, phone: nil, address_line1: nil, address_line2: nil, city: nil, region: nil, postal_code: nil, updated_at: Time.current)
      Location.where(primary: true).update_all(name: Location::PRIMARY_NAME) unless Location.exists?(primary: false, name: Location::PRIMARY_NAME)
    end
    # BIL-04: nobody is left to use a paid plan, so its subscription is cancelled (once committed).
    ActiveRecord.after_all_transactions_commit { CancelSubscriptionsJob.perform_later(business.id) } if business.stripe_customer_id
  end

  # The name and email written into other records: visit crew changes, teammates'
  # notifications about them, invitations they accepted, test emails they sent themselves.
  # Their open visits lose them as crew, so the work shows as unassigned.
  def scrub_names_left_elsewhere
    name, address = full_name, email
    Tenancy.across_businesses(reason: "deleting an account's personal data") do
      Notification.where(user_id: id).delete_all
      Notification.where(actor_id: id).find_each do |notification|
        pattern = /\b#{Regexp.escape(name)}\b/
        notification.update_columns(title: notification.title.to_s.gsub(pattern, FORMER_MEMBER), body: notification.body&.gsub(pattern, FORMER_MEMBER))
      end
      # Crew names are stored beside their ids: "crew"/"crew_ids", "added"/"added_ids", "removed"/"removed_ids".
      sides = %w[crew added removed]
      VisitEvent.where(sides.map { "data -> '#{_1}_ids' @> :ids" }.join(" OR "), ids: [ id ].to_json).find_each do |event|
        data = event.data.dup
        sides.each do |side|
          next unless data["#{side}_ids"].is_a?(Array)

          data[side] = Array(data[side]).each_with_index.map { |label, index| data["#{side}_ids"][index] == id ? FORMER_MEMBER : label }
        end
        event.update_columns(data:)
      end
      Invitation.where(accepted_by_id: id).update_all(email: deleted_email)
      LegalAcceptance.where(user_id: id).update_all(ip_address: nil, user_agent: nil) # the record of what was accepted stays
      EmailMessage.where(to: address).where(business_id: business_users.select(:business_id)).update_all(to: deleted_email)
      VisitAssignment.where(user_id: id, visit_id: Visit.open.select(:id)).delete_all
      business_users.active.includes(:business).each { RequestFollowUp.release!(self, _1.business, by: nil) } # CLI-07: back to New, in each history
    end
  end

  def business_in_use?(business)
    return true if business.business_users.active.where.not(user_id: id).exists?

    Tenancy.with_business(business) { BUSINESS_RECORDS.any? { |name| name.constantize.exists? } }
  end
end
