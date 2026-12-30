# A request for work (CLI-03): from the public request form, or entered by staff for a phone
# call or walk-in (CLI-04). It belongs to a client and, usually, one of their properties. What
# the person typed is kept on the request as submitted; matching them to an existing client
# never changes that client's details.
class ServiceRequest < ApplicationRecord
  include BusinessOwned
  include AtLocation # CAT-07

  STATUSES = %w[new in_progress quoted job_created archived].freeze # #621: job_created, straight to a job with Quotes off
  OPEN_STATUSES = %w[new in_progress].freeze # CLI-07: can be assigned and followed up
  SOURCES = %w[form phone email walk_in text other].freeze
  MAX_PHOTOS = 5 # until plans set their own (BIL-01)
  PHOTO_MAX_BYTES = 10.megabytes
  # The form's timing choices; staff-entered requests may say anything.
  TIMINGS = [ "As soon as possible", "In the next few weeks", "I'm flexible" ].freeze

  belongs_to_business_record :client
  belongs_to_business_record :property, optional: true
  belongs_to :created_by, class_name: "User", optional: true
  has_many :views, class_name: "ServiceRequestView", dependent: :delete_all
  has_many :notes, -> { order(:created_at, :id) }, class_name: "ServiceRequestNote", dependent: :delete_all
  has_many :quotes, -> { order(:created_at) }, dependent: :nullify
  has_many :jobs, -> { order(:created_at) }, dependent: :nullify # #621: made straight from it, with Quotes off
  # CLI-07: who's following it up, and the history of that.
  has_one :follow_up, class_name: "RequestFollowUp", inverse_of: :service_request, dependent: :delete
  has_many :events, -> { order(:occurred_at, :id) }, class_name: "ServiceRequestEvent", inverse_of: :service_request, dependent: :delete_all
  has_many_attached :photos do |attachable|
    attachable.variant :web, resize_to_limit: [ 640, 640 ], preprocessed: true
  end
  # JOB-06: photos the assignee takes on a site visit, with visits' limits (SitePhotos).
  has_many_attached :site_photos do |attachable|
    attachable.variant :thumb, resize_to_fill: [ 320, 320 ], preprocessed: true
    attachable.variant :web, resize_to_limit: [ 1600, 1600 ]
  end
  include SitePhotos
  include StorageUsage::Cap # #625: new photos must fit the plan's storage

  # JOB-06: set while the assignee passes it back (the note), for the history and notice.
  attr_accessor :passing_back

  normalizes :description, with: ->(value) { value.to_s.strip.presence }
  normalizes :timing, :contact_name, :contact_phone, with: ->(value) { value.to_s.squish.presence }
  normalizes :contact_email, with: ->(value) { value.to_s.strip.downcase.presence }

  validates :status, inclusion: { in: STATUSES }
  validates :description, presence: { message: "Say what they need." }, if: -> { source != "form" && services.empty? }
  validates :source, inclusion: { in: SOURCES }
  validates :description, length: { maximum: 5_000 }
  validates :timing, length: { maximum: 120 }
  validates :contact_name, length: { maximum: 120 }
  validate { errors.add(:photos, "can be at most #{MAX_PHOTOS}") if photos.size > MAX_PHOTOS }

  after_create_commit :notify, if: -> { source == "form" }
  after_create { ClientEvent.record!(client, :request_received, subject: self, by: created_by, source:) } # CLI-05

  scope :recent, -> { order(created_at: :desc, id: :desc) }

  LABELS = { "new" => "New", "in_progress" => "In progress", "quoted" => "Quoted", "job_created" => "Job made", "archived" => "Archived" }.freeze
  SOURCE_LABELS = { "form" => "Request form", "phone" => "Phone", "email" => "Email", "walk_in" => "In person", "text" => "Text", "other" => "Other" }.freeze
  def status_label = LABELS.fetch(status)

  # PLT-19 (owner, 2026-11-23): the request list's search, by client (name, phone, email or
  # address, as CLI-02 searches) or by what they asked for, accents ignored (#494), or its number.
  def self.search(query)
    query = query.to_s.strip
    return all if query.empty?

    where(SearchFolding.matches(arel_table[:description], query))
      .or(where(client_id: Client.search(query).select(:id)))
      .or(where(number: number_from(query))) # #591: "R-0012", "r12" or "12", as an owner reads it out
  end
  # "R-0012", "r12" or "12" => "R-0012"; anything else, nil.
  def self.number_from(query)
    digits = query.to_s.strip[/\A(?:r\s*-?\s*)?0*(\d{1,9})\z/i, 1] or return
    DocumentNumber.format(:request, digits.to_i)
  end

  def source_label = SOURCE_LABELS.fetch(source)
  def open? = OPEN_STATUSES.include?(status)

  # #497: they asked for it as soon as possible (the form's choice, or staff typing it), shown
  # in the list, the alert and on the request. Other timings stay quiet.
  def asap? = timing.to_s.downcase.gsub(/[^a-z ]/, "").squish.in?([ TIMINGS.first.downcase, "asap" ])

  # The new-request alert's title and the team email's subject.
  def alert_title = "New request from #{contact_name}#{", as soon as possible" if asap?}"

  # #591: the business's own request number, R-0001 (a per-business count, like Q-0001: it shows
  # a business only its own volume). Owners give it when they phone about a request.
  before_create { self.number ||= business.next_document_number(:request) }
  def reference = number

  # #511: the name typed on the form when it matched an existing client under a different name
  # (someone else using their email or phone), so lists and the timeline can show both; nil
  # otherwise, including the client's own requests under their own name.
  def typed_name
    return unless matched_existing_client && source == "form" && contact_name && client

    same = ->(name) { name.to_s.unicode_normalize(:nfkc).squish.casecmp?(contact_name.unicode_normalize(:nfkc).squish) }
    contact_name unless same.(client.display_name)
  end

  # F2 (#655): whether the request page calls them a new client. A form request knows whether it
  # matched someone; one staff logged is from a new client when the client was added for it (in
  # the day before) and has no earlier request, as when "New client" is used while logging a call.
  def new_client?
    return !matched_existing_client if source == "form"
    return false unless client && client.created_at > created_at - 1.day

    !client.service_requests.where(created_at: ...created_at).where.not(id:).exists?
  end

  # #289: how staff name it in lists (the number is on the request page).
  def title
    return "Request" if service_names.empty?

    "Request for #{service_names.first}#{" and #{service_names.size - 1} more" if service_names.size > 1}"
  end

  # CLI-04: opening a request records that this member has seen it.
  def viewed_by!(user)
    ServiceRequestView.upsert({ business_id:, service_request_id: id, user_id: user.id, viewed_at: Time.current },
                              unique_by: %i[service_request_id user_id], update_only: %i[viewed_at])
  end

  # Staff change the status by hand, except to Quoted: that happens when a quote is made.
  MANUAL_STATUSES = %w[new in_progress archived].freeze
  # CLI-07: archiving ends its follow-up, and so does setting it back to New (back in the pile
  # for anyone; assigning moves it on again). Under the request's lock, as assigning takes it.
  # `by` is who did it, for the history and notices.
  def move_to!(status, by: nil)
    raise ArgumentError, "Can't set status #{status.inspect} by hand" unless MANUAL_STATUSES.include?(status.to_s)

    with_lock do
      update!(status:)
      follow_up&.end!(by:, reason: ("archived" if status.to_s == "archived")) if %w[new archived].include?(status.to_s)
    end
  end

  class AlreadyQuoted < StandardError
    attr_reader :quote

    def initialize(quote) = super("This request was just quoted (#{quote.number}).").tap { @quote = quote }
  end

  # CLI-04: a quote from it that hasn't been sent yet (not a revision of a sent one), if any.
  def open_draft_quote = quotes.unarchived.where(status: "draft", revision: 1).reorder(:id).last

  # CLI-04: a draft quote from this request: its client and property (a property for the
  # typed address if the request has none, now that a staff member has checked it), its
  # services as lines with today's catalog prices (the location's, CAT-08), and its photos.
  # What they wrote goes in its internal notes, for the team only (#497, owner 2026-12-01).
  # `once: true` re-checks under the lock: while a quote from it is still an unsent draft, another
  # is refused with AlreadyQuoted carrying that draft (CLI-04, owner 2026-11-22: once it's been
  # sent, more quotes may follow). `refuse_archived` (QTE-07, from a follow-up, the default with
  # once) also refuses a request archived meanwhile, and one already quoted.
  def create_quote!(by:, once: false, refuse_archived: once)
    transaction do
      lock!
      raise ArgumentError, "This request was archived meanwhile." if refuse_archived && status == "archived"
      if once && (existing = open_draft_quote || (quotes.reorder(:id).last if refuse_archived && status == "quoted"))
        raise AlreadyQuoted, existing
      end

      property = self.property || property_matching_address
      location = work_location
      quote = Quote.start(client:, property:, created_by: by, location:)
      items = CatalogItem.where(id: services.map { _1["catalog_item_id"] }).index_by(&:id)
      overrides = LocationPrice.cents_at(location, items.values) # CAT-08: this location's prices
      rows = services.each_with_index.map do |service, index|
        item = items[service["catalog_item_id"]]
        base = { "key" => "request-#{index}", "name" => service["name"], "quantity" => "1" }
        item ? base.merge("catalog_item" => item.uid, "name" => item.name, "description" => item.description, "unit" => item.unit_label,
                          "unit_price" => item.price_at(location, overrides:)&.to_s || "0", "taxable" => item.taxable ? "1" : "0") : base
      end
      # #590 (R3-63): a request that named no service starts with one blank line to fill in.
      quote.sync_line_items(rows.presence || [ { "key" => "request-0", "name" => "", "quantity" => "1" } ])
      photos.each { quote.attachments.attach(_1.blob) }
      quote.service_request = self
      quote.internal_notes = description
      quote.save!
      update!(status: "quoted", property: property || self.property)
      follow_up&.end!(by:, reason: "quoted") # CLI-07
      quote
    end
  end

  # #621: with Quotes off, the request becomes a job directly, as create_quote! makes a draft:
  # the client, property and location, the services asked for at the catalog's prices (at this
  # location), the description as the job's internal notes and the request's photos. The request
  # becomes "Job made" and its follow-up ends. A second press returns the job the first made.
  def create_job!(by:)
    transaction do
      lock!
      return jobs.reorder(:id).last if status == "job_created" && jobs.exists?
      raise ArgumentError, "This request was archived meanwhile." if status == "archived"

      property = self.property || property_matching_address
      location = work_location
      job = Job.new(client:, property:, created_by: by, location:, service_request: self, internal_notes: description,
                    title: service_names.first(3).join(", ").presence || description.to_s.squish.truncate(80).presence || "Work for #{client.display_name}")
      items = CatalogItem.where(id: services.map { _1["catalog_item_id"] }).index_by(&:id)
      overrides = LocationPrice.cents_at(location, items.values) # CAT-08
      services.each_with_index do |service, index|
        item = items[service["catalog_item_id"]]
        row = { "name" => service["name"], "quantity" => "1" }
        row = row.merge("catalog_item" => item.uid, "name" => item.name, "description" => item.description, "unit" => item.unit_label,
                        "unit_price" => item.price_at(location, overrides:)&.to_s || "0", "taxable" => item.taxable ? "1" : "0") if item
        job.line_items.build.assign_row(row, position: index)
      end
      photos.each { job.attachments.attach(_1.blob) }
      job.save!
      update!(status: "job_created", property: property || self.property)
      follow_up&.end!(by:, reason: "job_created") # CLI-07
      job
    end
  end

  # JOB-06: one photo from the assignee on site. Returns an error sentence, or nil.
  def add_site_photo_from(file, by:) = add_site_photo(site_photos, file, by:, max: Visit::MAX_PHOTOS, max_bytes: Visit::PHOTO_MAX_BYTES,
                                                                     full: "This request already has the most site photos it can (#{Visit::MAX_PHOTOS}).")

  # JOB-07: open requests to book a follow-up for from the calendar, nobody's first, oldest first;
  # not ones whose follow-up is done (they wait for the quote or a pass back).
  def self.for_follow_up(limit:, location: nil)
    scope = where(status: OPEN_STATUSES).left_joins(:follow_up).where(request_follow_ups: { done_at: nil })
    scope = scope.where(location_id: location.id) if location
    scope.includes(:client, :property, follow_up: :user).order(Arel.sql("CASE WHEN request_follow_ups.id IS NULL THEN 0 ELSE 1 END"), :created_at, :id).limit(limit)
  end

  def service_names = services.map { _1["name"] }

  # #590: what the new draft's notice adds when the request named no service.
  def blank_line_note = (" The request didn't name a service, so it starts with one blank line: name it and give it a price." if services.empty?)

  # The service address as typed, one line ("12 Maple St, Austin, 06804").
  def address_line = address.values_at(*%w[address_line1 address_line2 city region postal_code]).compact.join(", ").presence

  # #654: where to go for a site visit: the request's property, the address as typed, else the
  # client's billing or only property (Client#visit_property). Nil when there's none at all.
  def site_property = property || (client&.visit_property unless address_line)
  def site_address = site_property&.one_line || address_line

  # Whether the acknowledgment email was queued (set when the request is created).
  def acknowledgment_queued? = @acknowledgment_queued == true

  # A quote made from this request was deleted: with none left, it's back to In progress.
  def quote_removed!
    update!(status: "in_progress") if status == "quoted" && !quotes.exists? # exists? always asks the database
  end

  # The client's property at the typed street address and postal code, if they have one. A new
  # address isn't added to the client here: the builder shows it, for staff to add if it's real.
  def property_matching_address
    return if address["address_line1"].blank?

    key = ->(line1, postal) { [ line1.to_s.squish.downcase, postal.to_s.delete(" ").downcase ] }
    wanted = key.(address["address_line1"], address["postal_code"])
    client.properties.find { key.(_1.address_line1, _1.postal_code) == wanted }
  end

  private

  def new_work_label = "a new request" # #622

  # #622: where a quote or job from this request starts: the request's location, unless a smaller
  # plan made it inactive (no new work starts there), then the location still taking work.
  def work_location = location.nil? || location.taking_work? ? location : business.working_location

  # The team hears about it. The person who sent it gets an acknowledgment if they gave an
  # email, the business's owner has confirmed their account (so a throwaway sign-up can't use
  # the platform's address to send its name to anyone, as AGENTS.md requires of client email),
  # and the business is under its hourly client email limit.
  def notify
    NotificationType.deliver("new_request", business:, subject: self,
                             title: alert_title, body: service_names.join(", ").presence || description,
                             path: Rails.application.routes.url_helpers.admin_service_request_path(self),
                             email: ->(user) { NewRequestMailer.with(business_id:, request_id: id, user_id: user.id).received })
    return if contact_email.blank? || !business.owner&.can_send_to_clients? || EmailMessage.hourly_limit_reached?

    RequestMailer.send_later(:received, business:, to: contact_email, kind: "request_received", related: self, request_id: id)
    @acknowledgment_queued = true
  end
end
