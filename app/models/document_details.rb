# #581: the business and client details a quote or invoice shows (SentDetails): the snapshot it
# was sent with, or the live records (a draft, or a document sent before snapshots existed).
#
#   details = quote.details             # frozen once sent
#   details.business.name               # the business's name as sent
#   details.business.branding           # its logo and colour as sent
#   details.contact.contact_phone       # the location's (CAT-07) phone as sent
#   details.client_name / client_company / property_lines / billing_lines
#
# `business` and `contact` stand in for the live Business and Location (or Business) in views:
# everything not frozen (the time zone, hours, plan) is the live record's.
class DocumentDetails
  attr_reader :document

  # #673: the business's email as clients may see it (a confirmed one, else the owner's).
  def self.capture(document)
    business = document.business
    contact = document.contact
    {
      "business" => { "name" => business.name, "email" => business.contact_email, "phone" => business.phone, "website" => business.website,
                      "address_lines" => business.address_lines, "brand_color" => business.brand_color,
                      "logo_blob_id" => (business.logo.blob.id if business.logo.attached?) },
      "contact" => { "label" => contact.contact_label, "phone" => contact.contact_phone, "email" => contact.contact_email,
                     "address_lines" => contact.address_lines },
      "client" => { "name" => document.client.display_name, "company" => document.client.company_name },
      "property" => document.property && { "address_lines" => document.property.address_lines },
      "billing" => document.client.billing_property&.then { { "address_lines" => _1.address_lines } }, # #656
      "captured_at" => Time.current.utc.iso8601(6)
    }
  end

  def initialize(document, live:)
    @document = document
    @live = live
  end

  def live? = @live
  def frozen? = !@live

  def business
    @business ||= live? ? document.business : SentBusiness.new(document.business, data.fetch("business", {}))
  end

  def contact
    @contact ||= if live? then document.contact
    else
      live = document.contact
      SentContact.new(live, data.fetch("contact", {}), business)
    end
  end

  # The client block is emptied when the client's details are erased (INS-02): the live,
  # erased client is shown then.
  def client_name = frozen_client("name") { document.client.display_name }
  def client_company = frozen_client("company") { document.client.company_name }

  # #588 (R3-52): the company under the client's name, unless it is the name ("Stonecraft LLC"
  # once, not twice).
  def client_company_line
    company = client_company.presence or return
    company unless company.squish.casecmp?(client_name.to_s.squish)
  end

  def property_lines
    return document.property&.address_lines.to_a if live? || data["property"].blank?

    data.dig("property", "address_lines").to_a
  end

  # #656: the client's billing address, for an invoice's "Bill to". A snapshot taken before it was
  # captured shows none, as its stored PDF does; a document with no snapshot reads the live one.
  def billing_lines
    return document.client.billing_property&.address_lines.to_a if live?

    data.dig("billing", "address_lines").to_a
  end

  def branding = business.branding

  # Who the client contacts: the business, and the location's name when it has several.
  def contact_name = [ business.name, contact.contact_label ].compact.join(" · ")
  def contact_reachable? = contact.contact_phone.present? || contact.contact_email.present?

  private

  def data = document.sent_details || {}

  def frozen_client(key)
    client = data["client"]
    return yield if live? || client.blank?

    client[key]
  end

  # The business as it was when the document went out.
  class SentBusiness < SimpleDelegator
    def initialize(business, data)
      super(business)
      @data = data
    end

    def name = @data["name"].presence || __getobj__.name
    def email = @data["email"]
    def phone = @data["phone"]
    def website = @data["website"]
    def brand_color = @data["brand_color"]
    def address_lines = @data["address_lines"].to_a
    def contact_label = nil
    def contact_phone = phone
    def contact_email = email
    def branding = Branding.new(self)
    def quote_next_steps = quote_approved_message || "#{name} has your approval and will be in touch to schedule the work."

    # The logo it went out with (Branding reads this instead of the business's): nil when it had none.
    def frozen_logo_attachment
      blob_id = @data["logo_blob_id"] or return
      @frozen_logo_attachment ||= sent_logos_attachments.find { _1.blob_id == blob_id }
    end

    def is_a?(klass) = super || __getobj__.is_a?(klass)
    alias kind_of? is_a?
  end

  # The location (or business) the document is from, with its contact details as sent; its
  # hours and time zone are the live ones.
  class SentContact < SimpleDelegator
    def initialize(contact, data, business)
      super(contact)
      @data = data
      @business = business
    end

    def contact_label = @data["label"]
    def contact_phone = @data["phone"]
    def contact_email = @data["email"]
    def address_lines = @data["address_lines"].to_a
    def name = __getobj__.is_a?(Business) ? @business.name : __getobj__.name
  end
end
