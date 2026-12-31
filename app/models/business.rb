# Primary business entity containing core company information.
#
# The Business model represents a company or organization that provides services
# through the Shadetree platform. Each business has an owner (User) and can have
# multiple members (see BusinessUser).
#
# @attr [String] name Business name (required)
# @attr [String] industry Business industry type
# @attr [String] address_line1/address_line2/city/region/postal_code/country Structured address
# @attr [Text] description Business description
# @attr [String] timezone Business timezone
# @attr [String] email Primary business email (required)
# @attr [String] phone Primary business phone
# @attr [String] website Business website URL
# @attr [String] currency Business currency (default: 'USD')
# @attr [String] brand_color Primary brand color (default: Branding::DEFAULT_COLOR)
# @attr [Boolean] active Business status (default: true)
# @attr [Integer] owner_id Business owner (foreign key to users)
class Business < ApplicationRecord
  # ACC-05 replaced the step-based setup; the column is dropped in a later migration.
  self.ignored_columns += %w[onboarding_step]

  # Relationships
  belongs_to :owner, class_name: "User"
  belongs_to :plan # BIL-01: new businesses start on the default plan (Free)
  belongs_to :trial_plan, class_name: "Plan", optional: true # BIL-05
  belongs_to :comp_plan, class_name: "Plan", optional: true # OPS-04
  has_many :business_users, dependent: :destroy
  has_many :users, through: :business_users
  has_many :closures # CAT-06; the database removes them with the business
  has_many :locations # CAT-07; likewise
  has_many :operator_notes # OPS-02; internal, and the database removes them with the business
  has_one :subscription # BIL-04: mirrored from Stripe; read it with the business's tenancy set
  has_many :payment_accounts # PAY-03; one connected at a time (see #payment_account)

  # Callbacks
  before_validation { self.uid ||= SecureRandom.base58(BusinessOwned::UID_LENGTH) if new_record? }
  before_validation(if: :new_record?) { self.plan ||= Plan.default! }

  # BIL-01: how many businesses on a free plan one person may own (09-billing: limits are per
  # business, with a cap on free businesses per user).
  FREE_BUSINESSES_PER_OWNER = 3

  # One per loaded business, so a page counts usage once (reload starts afresh).
  def entitlements = @entitlements ||= Entitlements.for(self)

  def reload_entitlements = @entitlements = nil
  # PAY-03: the connected Stripe account, if any (one per business, for all its locations).
  # #289: the only active member with this permission, or nil when there are none or several
  # (a one-person crew is pre-ticked on a new visit; JOB-06's follow-ups can use it too).
  def sole_member_who_can(permission)
    members = business_users.active.includes(:user).select { _1.can?(permission) }
    members.first if members.one?
  end

  def payment_account
    return @payment_account if defined?(@payment_account)

    @payment_account = Tenancy.with_business(self) { PaymentAccount.current }
  end

  # PAY-04: whether clients can pay this business's invoices online.
  def accepts_online_payments? = payment_account&.accepts_payments? == true

  def reload(...)
    @entitlements = @primary_location = @working_location = nil
    remove_instance_variable(:@payment_account) if defined?(@payment_account)
    remove_instance_variable(:@locations_paused) if defined?(@locations_paused)
    remove_instance_variable(:@multiple_locations) if defined?(@multiple_locations)
    super
  end

  validate :plan_overrides_are_valid
  validate :within_free_businesses_per_owner, on: :create
  before_save :set_default_brand_color
  after_create :add_owner_to_business_users
  after_create :create_primary_location # CAT-07
  after_create :start_trial # BIL-05
  after_update :keep_booked_clock_times, if: :saved_change_to_timezone? # owner, 2026-12-01
  after_update_commit(if: -> { saved_change_to_plan_overrides? || saved_change_to_plan_id? }) { TeamLimit.sync!(self) } # #579: the console's "over the team limit since"

  # Validations
  validates :name, presence: true, length: { maximum: 120 }
  # Required when an owner sets a business up (ACC-02); records created elsewhere may skip it.
  validates :industry, presence: { message: "helps us set things up. Pick the closest one" }, on: :setup
  validates :email, format: { with: URI::MailTo::EMAIL_REGEXP }, allow_blank: true
  validates :owner_id, presence: true
  # PLT-24 (#604): the business's language, for its business activity. Team members and clients
  # without their own follow it (looked up, not copied). Phase 1 saves it; phase 2 uses it.
  validates :locale, inclusion: { in: ->(_) { I18n.available_locales.map(&:to_s) } }
  validates :brand_color, format: { with: /\A#[0-9A-Fa-f]{6}\z/, message: "should be a color like #047857" }, allow_blank: true
  normalizes :brand_color, with: ->(color) { color.to_s.strip.downcase.sub(/\A(?=\h{6}\z)/, "#").presence }

  # CAT-02: the uploaded logo. Branding::LOGO_SIZES are the sizes pages, emails and PDFs use.
  LOGO_TYPES = LogoUpload::FORMATS.values.map(&:first).freeze
  LOGO_MAX_BYTES = LogoUpload::MAX_BYTES
  # Every size is made in the background right after upload, so emails and PDFs never resize a
  # large original while they're being sent.
  has_one_attached :logo do |attachable|
    Branding::LOGO_SIZES.each { |name, transform| attachable.variant name, **transform, saver: { strip: true }, preprocessed: true }
  end
  validate { errors.add(:logo, @logo_error) if @logo_error }
  # #581: every logo a quote or invoice went out with, so replacing or removing the logo doesn't
  # delete the file a sent document still shows (a blob is purged only once nothing holds it).
  has_many_attached :sent_logos do |attachable|
    Branding::LOGO_SIZES.each { |name, transform| attachable.variant name, **transform, saver: { strip: true } }
  end
  attr_accessor :remove_logo
  before_save { logo.purge_later if ActiveModel::Type::Boolean.new.cast(remove_logo) && attachment_changes["logo"].nil? && logo.attached? }
  validates :currency, inclusion: { in: Money::CURRENCIES.keys }, allow_blank: true

  # QTE-11 (owner, 2026-12-19): Mark approved's one-tap choices, each filling in the note.
  # Settings → Workflow edits them; none is fine (the dialog then just asks for a note).
  APPROVAL_CHOICES_MAX = 8
  APPROVAL_CHOICE_LENGTH = 60
  normalizes :approval_choices, with: ->(choices) { Array(choices).map { _1.to_s.squish }.compact_blank.uniq(&:downcase) }
  validate do
    if approval_choices.size > APPROVAL_CHOICES_MAX
      errors.add(:approval_choices, "can be at most #{APPROVAL_CHOICES_MAX}")
    elsif (long = approval_choices.find { _1.length > APPROVAL_CHOICE_LENGTH })
      errors.add(:approval_choices, "must each be #{APPROVAL_CHOICE_LENGTH} characters or fewer (“#{long.truncate(20)}”)")
    end
  end
  validate :timezone_must_be_known
  validate { hours.problems.each { errors.add(:weekly_hours, :invalid, message: _1) } }
  validates :industry, inclusion: { in: ->(_) { Industry.keys }, message: "isn't one we know" }, allow_blank: true
  validates :country, inclusion: { in: ->(_) { Country.codes }, message: "isn't supported yet" }
  validates :website, format: { with: %r{\Ahttps?://\S+\.\S+\z}i, message: "should start with https://" }, allow_blank: true
  validates :address_line1, :address_line2, :city, :region, :postal_code, length: { maximum: 255 }
  # JOB-11: Settings → Jobs.
  validates :time_rounding_minutes, inclusion: { in: TimeTracking::ROUNDING, message: "should be one of the choices" }
  validates :time_over_estimate, inclusion: { in: TimeTracking::OVER_ESTIMATE, message: "should be one of the choices" }
  validates :quote_expiry_days, numericality: { only_integer: true, in: 1..365 }
  validates :invoice_due_days, numericality: { only_integer: true, in: 0..365 }
  validates :quote_number_prefix, :invoice_number_prefix,
            format: { with: /\A[A-Z0-9][A-Z0-9-]{0,7}\z/, message: "use up to 8 capital letters, digits or dashes" }
  validates :quote_terms, :invoice_terms, length: { maximum: 5_000 }
  # QTE-08: the most a quote technicians send without review may total, tax included (nil: no cap).
  include HasMoney
  money :without_review_cap, currency: -> { currency_code }
  validate { errors.add(:without_review_cap, "can't be negative") if without_review_cap_cents&.negative? }
  validates :quote_approved_message, length: { maximum: 500 }
  validates :payment_instructions, length: { maximum: 1_000 }
  before_validation :default_currency_from_country, if: :new_record?
  # #493: trailing dashes (and spaces between them) are dropped ("ABC-Q -" is saved as "ABC-Q"):
  # numbers add their own.
  normalizes :quote_number_prefix, :invoice_number_prefix, with: ->(prefix) { DocumentNumber.trim_prefix(prefix).upcase }
  # Adds https:// only when no scheme was typed, so "ftp://…" still fails the format check.
  normalizes :website, with: ->(url) { url.strip.then { _1.blank? || _1.match?(%r{\A[a-z][a-z0-9+.-]*://}i) ? _1 : "https://#{_1}" } }
  # Store IANA identifiers ("America/New_York"), which is what the settings select offers.
  normalizes :timezone, with: ->(zone) { ActiveSupport::TimeZone[zone.to_s.strip]&.tzinfo&.identifier || zone.to_s.strip.presence }

  # CLI-03: the public request page lives at /request/<handle>. Owners and Admins can change
  # the handle (old links then stop working); new businesses get one from their name.
  HANDLE_FORMAT = /\A[a-z0-9](?:[a-z0-9-]{1,38}[a-z0-9])\z/
  RESERVED_HANDLES = %w[admin api app assets help login new request requests settings shadetree signup support www].freeze
  normalizes :handle, with: ->(handle) { handle.to_s.strip.downcase }
  normalizes :request_form_intro, with: ->(text) { text.to_s.strip.presence }
  before_validation(if: :new_record?) { self.handle = self.class.available_handle(name) if handle.blank? } # any context (setup)
  validates :handle, presence: true, uniqueness: { case_sensitive: false },
                     format: { with: HANDLE_FORMAT, message: "use 3 to 40 lowercase letters, digits or dashes, starting and ending with a letter or digit" },
                     exclusion: { in: RESERVED_HANDLES, message: "is reserved. Try another" }
  validates :request_form_intro, length: { maximum: 500 }
  # #580: a business renamed after it has sent documents has its client email held until Shadetree
  # has had a quick look (Ops::SendReviewsController releases it, or suspends the business).
  SEND_REVIEW_NOTICE = "Held for a quick check by Shadetree (usually within a few hours)."
  SEND_REVIEW_LINK_ALERT = "Your business name changed, so Shadetree is doing a quick check before your next send (usually within a few hours). " \
                           "Until then, send it by email: it goes out as soon as it's checked."
  # #673: scam wording in the first 14 days (ScamWording), or clients' reports (AbuseReport). Members
  # aren't told which: a report stays between the client and Shadetree.
  SEND_REVIEW_REASONS = %w[rename wording reports].freeze
  SEND_REVIEW_CHECK_ALERT = "Shadetree is doing a quick check before your next send (usually within a few hours). " \
                            "Until then, send it by email: it goes out as soon as it's checked."
  # A change of case, spacing or punctuation only ("oakline lawn" → "Oakline Lawn") isn't a rename.
  after_update :request_send_review, if: -> { saved_change_to_name? && renamed? && !send_review_pending? && sent_documents? }
  after_update(if: -> { saved_change_to_payment_instructions? || saved_change_to_quote_terms? || saved_change_to_invoice_terms? }) do
    check_wording!("payment instructions or terms", payment_instructions, quote_terms, invoice_terms) # #673
  end

  # #580: no payment, bank or platform brand in the name or handle (BrandBlocklist), on sign-up and
  # on rename; names already saved aren't re-checked until they change.
  validate :not_a_brand
  include CheckedContactDetails # #673: no Shadetree or brand email; the phone checked like a client's

  # A free handle based on a business name ("Oakline Lawn & Care" -> "oakline-lawn-care"). #498:
  # apostrophes go, rather than becoming dashes ("Big Sal's" -> "big-sals"); existing handles stay.
  def self.available_handle(name)
    base = name.to_s.delete("'`´‘’ʼ").parameterize.tr("_", "-").squeeze("-").first(34).delete_prefix("-").sub(/-+\z/, "")
    base = "business-#{base}".first(34).sub(/-+\z/, "") if base.length < 3 || RESERVED_HANDLES.include?(base)
    candidates = [ base, *(2..50).map { "#{base}-#{_1}" } ]
    taken = where(handle: candidates).pluck(:handle)
    candidates.find { !taken.include?(_1) } || "#{base}-#{SecureRandom.alphanumeric(4).downcase}"
  end

  # Scopes
  scope :active, -> { where(active: true) }
  scope :by_industry, ->(industry) { where(industry: industry) }


  # Instance methods

  # Opaque id for URLs and forms (ADR 0014).
  def to_param = uid

  # How long a visit usually takes in this industry (CAT-05), for scheduling defaults.
  def default_visit_minutes = IndustryPreset.for(industry)&.default_visit_minutes || 60

  def industry_name = Industry.name_for(industry) || industry

  def country_entry = Country.find(country)

  # Address lines as they appear on documents, skipping blanks.
  def address_lines = AddressLines.for(self)

  # Who clients deal with (CAT-07): a Location answers the same, for its documents.
  def contact_label = nil
  def contact_phone = phone
  # #673 (D3): an unconfirmed business email isn't shown or replied to; the owner's confirmed
  # sign-in email stands in until it's confirmed (CheckedContactDetails).
  def contact_email = email_confirmed? ? email : (owner_sign_in_email if email.present?)
  def owner_sign_in_email = (owner.email if owner&.confirmed?)

  # CAT-07: the location the profile describes, made with the business.
  def primary_location
    @primary_location ||= Tenancy.with_business(self) { Location.find_by(primary: true) }&.tap { _1.association(:business).target = self }
  end

  # #621: the business's workflow. Requests and Quotes can each be switched off (Settings → How you
  # work); Jobs and Invoices are always on. Switching a stage off hides it, never its data.
  def requests_on? = requests_enabled?
  def quotes_on? = quotes_enabled?
  # F2 (#655): what a service without a price says, and where it's priced instead.
  def unpriced_label = quotes_on? ? "Price on quote" : "Priced on the job"
  def priced_where = quotes_on? ? "on each quote" : "on each job"
  # The public request form takes requests only while Requests are on, and the form is.
  def request_form_open? = requests_enabled? && request_form_enabled?

  # #618 (#621's follow-up to #614): the workflow as one word, for analytics ("First Client Served")
  # and the operator funnel's split. Labels are the operator's.
  WORKFLOWS = { "full" => "Requests and quotes", "no_requests" => "Quotes, no requests",
                "no_quotes" => "Requests, no quotes", "jobs_only" => "Jobs and invoices only" }.freeze
  def self.workflow_key(requests:, quotes:)
    if requests && quotes then "full"
    elsif quotes then "no_requests"
    elsif requests then "no_quotes"
    else "jobs_only"
    end
  end

  def workflow_key = Business.workflow_key(requests: requests_enabled?, quotes: quotes_enabled?)

  # Whether the business has ever added a second location (archived ones count): until then
  # nothing about locations shows anywhere.
  def multiple_locations?
    return @multiple_locations if defined?(@multiple_locations)

    @multiple_locations = Tenancy.with_business(self) { Location.count > 1 }
  end

  # Locations new work can go to, main first.
  def active_locations = Tenancy.with_business(self) { Location.active.ordered.to_a }

  # #622: where new work starts when nothing else says: the main location, unless a smaller plan
  # left another one active instead (the owner's choice on the downgrade summary).
  def working_location
    @working_location ||= primary_location&.taking_work? ? primary_location : (active_locations.first || primary_location)
  end

  # Forgets the cached working location and paused state (after #622 changes the locations).
  def reload_working_location
    @working_location = nil
    remove_instance_variable(:@locations_paused) if defined?(@locations_paused)
  end

  # #622: whether a smaller plan has made some locations inactive. The business then works as a
  # one-location business: no location filter or choice on forms, new work at the active one.
  def locations_paused?
    return @locations_paused if defined?(@locations_paused)

    @locations_paused = multiple_locations? && Tenancy.with_business(self) { Location.inactive.exists? }
  end

  # Whether lists can be filtered, and documents placed, by location (CAT-07): once there's a
  # second location, unless the plan has paused all but one (#622).
  def location_choices? = multiple_locations? && !locations_paused?

  # What a quote or invoice copies when it's created, so later profile changes never alter it
  # (CAT-01). QTE-01 and INV-01 store this on the document.
  def document_snapshot
    {
      "name" => name, "email" => email, "phone" => phone, "website" => website,
      "address_lines" => address_lines, "currency" => currency_code
    }
  end

  # Money, time and numbering conventions (ADR 0013).

  # QTE-05: what a client is told after approving a quote (settings → documents).
  normalizes :quote_approved_message, with: ->(text) { text.to_s.strip.presence }
  def quote_next_steps = quote_approved_message || "#{name} has your approval and will be in touch to schedule the work."

  # NTF-07: Settings → Text messages: which kinds go out, and when (minutes after midnight).
  # NTF-08: what else happens when a client with no open work texts.
  normalizes :text_idle_reply, with: -> { _1.to_s.strip.presence }
  validates :text_idle_action, inclusion: { in: TextConversation::IDLE_ACTIONS }
  validates :text_idle_reply, length: { maximum: TextConversation::IDLE_REPLY_LENGTH }
  validates :text_idle_reply, presence: { message: "Say what to reply." }, if: -> { text_idle_action == "reply" }
  validates :text_hours_from, :text_hours_until, inclusion: { in: TextHours::CHOICES }
  validate { errors.add(:text_hours_until, "has to be later than From") if !text_any_time? && text_hours_from.to_i >= text_hours_until.to_i }

  # PAY-02 (#492): how clients can pay other than online (check, cash, bank transfer), in the
  # owner's words, beside what's due on the invoice page and PDF.
  normalizes :payment_instructions, with: ->(text) { text.to_s.gsub(/\r\n?/, "\n").strip.presence } # line breaks as one character, before the length check

  # ACC-05's product metric: seconds from setting the business up (straight after sign-up for a
  # new owner) to its first quote sent. From the business, not the owner, so a second business or
  # a change of owner doesn't skew it. `bin/rails onboarding:time_to_first_quote` summarizes it.
  def seconds_to_first_quote
    (first_quote_sent_at - created_at).round if first_quote_sent_at
  end

  def currency_code = currency.presence || "USD"

  def money(amount) = Money.parse(amount, currency_code)

  # The business's ActiveSupport::TimeZone. Times are stored in UTC and shown in this zone.
  def time_zone
    ActiveSupport::TimeZone[timezone.to_s] || ActiveSupport::TimeZone["UTC"]
  end

  # #646: no zone, or UTC (what a privacy browser reports): times show in UTC, so Home and every
  # "Times in UTC" ask the owner to set it.
  UTC_ZONES = %w[UTC Etc/UTC].freeze
  def time_zone_unset? = ActiveSupport::TimeZone[timezone.to_s].nil? || time_zone.tzinfo.identifier.in?(UTC_ZONES)

  # Run a block (a job, a mailer, a PDF render) in the business's zone.
  def use_time_zone(&) = Time.use_zone(time_zone, &)

  # Today in the business's zone; use this, not Date.today, for due dates and "today" views.
  def today = time_zone.today

  # A wall-clock time on a local date, e.g. a 09:00 visit on 2026-03-08, as a TimeWithZone.
  # Times skipped by a spring-forward move ahead an hour (02:30 becomes 03:30); times repeated
  # by a fall-back resolve to the first occurrence.
  def local_time(date, clock)
    hour, minute = clock.to_s.split(":").map { Integer(_1, 10) }
    time_zone.local(date.year, date.month, date.day, hour, minute || 0)
  end

  def next_document_number(kind) = DocumentNumber.next!(self, kind)

  def add_user(user, role: "technician")
    business_users.create!(user: user, role: role, active: true)
  end

  def remove_user(user)
    business_users.where(user: user).destroy_all
  end

  # Logo, brand color and what's derived from them (CAT-02).
  def branding = Branding.new(self)

  # Weekly opening hours (CAT-06); OpeningHours combines them with closures.
  def hours = WeeklyHours.new(weekly_hours)

  # JOB-05: which visit emails clients get (each on unless turned off in settings). JOB-12's
  # "On my way" is off until the business turns it on, existing businesses included.
  CLIENT_VISIT_EMAILS = { "scheduled" => "Visit booked", "changed" => "Visit moved", "cancelled" => "Visit cancelled",
                          "reminder" => "Reminder the day before", "on_my_way" => "On my way" }.freeze
  CLIENT_VISIT_EMAILS_OFF_BY_DEFAULT = %w[on_my_way].freeze
  def client_visit_email?(kind) = client_visit_emails.fetch(kind.to_s, !CLIENT_VISIT_EMAILS_OFF_BY_DEFAULT.include?(kind.to_s)) != false

  # From the settings form ("1"/"0" per kind); a kind not given keeps its current setting.
  def client_visit_emails=(values)
    values = (values.respond_to?(:to_unsafe_h) ? values.to_unsafe_h : values.to_h).stringify_keys
    super(CLIENT_VISIT_EMAILS.keys.to_h do |kind|
      [ kind, values.key?(kind) ? ActiveModel::Type::Boolean.new.cast(values[kind]) != false : client_visit_email?(kind) ]
    end)
  end

  # JOB-05: day-before reminders go out from this hour, business time.
  VISIT_REMINDER_HOUR = 10

  # Every logo goes through LogoUpload: decoded, size-checked and stripped of metadata. A
  # rejected file leaves the current logo in place and adds an error on save; a blank
  # value (no file chosen) changes nothing.
  def logo=(attachable)
    result = LogoUpload.prepare(attachable)
    @logo_error = result.error
    super(result.attachable) if result.attachable
  end

  # #580: a name as letters and digits only, for telling a rename from a tidy-up.
  def self.name_key(name) = name.to_s.downcase.gsub(/[^\p{L}\p{N}]/, "")

  # #580: a rename since the last check, so client email waits for an operator.
  def send_review_pending? = send_review_requested_at.present?

  def renamed_for_review? = send_review_reason.in?([ nil, "rename" ])

  # What members are told when a client link can't be handed out during the check.
  def send_review_link_alert = renamed_for_review? ? SEND_REVIEW_LINK_ALERT : SEND_REVIEW_CHECK_ALERT

  # #673: client email waits for an operator (Ops::SendReviewsController). Once per check.
  def request_send_review!(reason:, detail: nil)
    return if send_review_pending?

    update_columns(send_review_requested_at: Time.current, send_review_reason: reason, send_review_detail: detail.to_s.first(255).presence)
  end

  # #673 (D3): scam wording in a business's first 14 days holds its client email for a check.
  def check_wording!(where, *texts)
    return if send_review_pending? || created_at.nil? || created_at <= NewAccountLimits::DAYS.days.ago

    found = ScamWording.match(texts.compact.join("\n")) or return
    request_send_review!(reason: "wording", detail: "#{found} in #{where}")
  end

  # #581: keeps the current logo for documents being sent with it (SentDetails).
  def keep_sent_logo!
    return unless logo.attached? && attachment_changes["logo"].nil?
    return if sent_logos_attachments.any? { _1.blob_id == logo.blob.id }

    sent_logos.attach(logo.blob)
  end

  def sent_documents? = Tenancy.with_business(self) { Quote.where.not(sent_at: nil).exists? || Invoice.where.not(sent_at: nil).exists? }

  # The operator's decision: the held email goes, and sends go straight out again.
  def clear_send_review! = update_columns(send_review_requested_at: nil, send_review_previous_name: nil, send_review_reason: nil, send_review_detail: nil, updated_at: Time.current)

  # OPS-04: an operator stops a business (spam, abuse, a dispute). It stops being active, so its
  # members see a contact-support page, client links show "unavailable", its request form and
  # automations stop and queued client email isn't sent. Reactivating restores all of it.
  def suspended? = suspended_at.present?

  def suspend!(reason:)
    raise ArgumentError, "a closed business can't be suspended" unless active? || suspended?

    update_columns(active: false, suspended_at: Time.current, suspension_reason: reason, updated_at: Time.current)
  end

  def reactivate!
    raise ArgumentError, "only a suspended business can be reactivated" unless suspended?

    since = suspended_at
    # One transaction: other processes only see the business active once the missed runs are
    # skipped, so the sweep can't send them in between (NTF-04: nothing weeks old goes out).
    transaction do
      Automation.skip_missed_during_suspension(self, since:)
      update_columns(active: true, suspended_at: nil, suspension_reason: nil, updated_at: Time.current)
    end
  end

  def user_role(user)
    business_users.find_by(user: user)&.role
  end

  private

  def renamed? = self.class.name_key(name_before_last_save) != self.class.name_key(name)

  def request_send_review
    update_columns(send_review_requested_at: Time.current, send_review_previous_name: name_before_last_save, send_review_reason: "rename")
  end

  def not_a_brand
    name_brand = BrandBlocklist.match(name) if new_record? || will_save_change_to_name?
    errors.add(:name, BrandBlocklist.message(name_brand)) if name_brand
    handle_brand = BrandBlocklist.match(handle) if !name_brand && (new_record? || will_save_change_to_handle?)
    errors.add(:handle, BrandBlocklist.message(handle_brand)) if handle_brand
  end

  # BIL-01: comped limits are whole numbers or nil (unlimited); comped features true or false.
  def plan_overrides_are_valid
    problems = Plan.override_problems(plan_overrides)
    errors.add(:plan_overrides, problems.to_sentence) if problems.any?
  end

  # BIL-01: one person may own FREE_BUSINESSES_PER_OWNER businesses on a free plan. The owner's
  # row is locked while counting, so two at once can't both slip under the cap.
  def within_free_businesses_per_owner
    return unless owner && plan&.free?

    owner.lock! if owner.persisted? && self.class.connection.transaction_open?
    # BIL-05: a business on a trial hasn't paid, so it counts as free.
    count = Business.where(owner:).where(plan_id: Plan.free.select(:id)).or(Business.where(owner:, billing_status: "trialing")).count
    return if count < FREE_BUSINESSES_PER_OWNER

    errors.add(:base, "You already own #{FREE_BUSINESSES_PER_OWNER} businesses on the free plan. A paid plan on one of them makes room for another.")
  end

  # BIL-05: a new business tries the configured paid plan for Billing.trial_days (0: no trial).
  def start_trial
    plan = Billing.trial_plan or return

    update_columns(trial_plan_id: plan.id, trial_ends_at: Billing.trial_days.days.from_now)
    Billing::PlanResolver.apply!(self)
    Tenancy.with_business(self) { BillingEvent.record!("trial_started", details: { "plan" => plan.name, "ends_on" => trial_ends_at.to_date.iso8601 }) }
  end

  def default_currency_from_country
    self.currency = Country.currency_for(country) if currency.blank? || (currency == "USD" && country != "US" && !currency_changed?)
  end

  # Owner, 2026-12-01: after a time zone change, open visits and request follow-ups on the
  # business's clock (the main location's, and locations left on "same as the business") keep
  # their clock times on their own date (ClockTimes). Past ones not yet completed or cancelled move
  # too (they're still to be done or recorded); finished ones keep the moment they happened.
  def keep_booked_clock_times
    from = ActiveSupport::TimeZone[timezone_before_last_save.to_s] || ActiveSupport::TimeZone["UTC"]
    Tenancy.with_business(self) do
      here = Location.where(primary: true).or(Location.where(timezone: [ nil, "" ])).select(:id)
      ClockTimes.keep(Visit.open.where(job_id: Job.where(location_id: here).or(Job.where(location_id: nil)).select(:id)), from:, to: time_zone)
      ClockTimes.keep(RequestFollowUp.where(done_at: nil, service_request_id: ServiceRequest.where(location_id: here).or(ServiceRequest.where(location_id: nil)).select(:id)),
                      from:, to: time_zone)
    end
  end

  def timezone_must_be_known
    return if timezone.blank? || ActiveSupport::TimeZone[timezone.to_s]

    errors.add(:timezone, "is not a time zone we recognise")
  end

  def set_default_brand_color
    self.brand_color = Branding::DEFAULT_COLOR if brand_color.blank?
  end

  def create_primary_location
    Tenancy.with_business(self) { Location.create!(primary: true, name: city.to_s.strip.presence&.first(60) || Location::PRIMARY_NAME, country:) }
  end

  def add_owner_to_business_users
    # Automatically add the owner to business_users with owner role; they're offered the tour (ACC-08)
    business_users.create!(user: owner, role: "owner", active: true, tour_status: "offered", tour_offered_at: Time.current) unless business_users.exists?(user: owner)
  end
end
