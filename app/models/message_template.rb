# NTF-03: a business's own wording for a client-facing email (kind), or an extra template of
# its own (no kind, a name) to start a quote or invoice email from, and for automations
# (NTF-04). Each editable message in
# EmailCatalog has a default (DEFINITIONS) that matches what the product sends; saving one
# makes it "customized", and deleting it goes back to the default. Only the subject and the
# opening text are editable: the branded layout, the summary, the button to the client's page
# and the footer stay fixed, so a template can't hide the link or the business's details.
#
# Text is plain: placeholders like {{client_first_name}} are filled in when the email is built,
# and everything is escaped, so markup shows as typed (and is refused when saving).
#
#   template = MessageTemplate.for_kind("quote_sent")      # nil: the default is used
#   MessageTemplate.render("Hi {{client_first_name}}", { "client_first_name" => "Maria" })
class MessageTemplate < ApplicationRecord
  include BusinessOwned
  include ScamWordingCheck
  checks_wording :subject, :body, where: -> { "an email template" } # #673

  Definition = Data.define(:kind, :subject, :body, :placeholders, :hint)

  # Every placeholder, with what it's filled with (shown beside the editor).
  PLACEHOLDERS = {
    "client_first_name" => "The client's first name, like Maria. A company gets its whole name, like Stonecraft LLC, and with no name “Hi {{client_first_name}},” reads “Hello,”",
    "client_name" => "The client's full name",
    "business_name" => "Your business name",
    "your_name" => "Your first name (whoever sends it)",
    "quote_number" => "The quote number, like Q-1041",
    "quote_title" => "The quote's title",
    "invoice_number" => "The invoice number, like INV-2210",
    "invoice_title" => "The invoice's title",
    "total" => "The total, like $1,250.00",
    "balance" => "What's left to pay",
    "valid_until" => "The quote's valid-until date",
    "due_date" => "The invoice's due date",
    "visit_window" => "The visit's day and time, like Tue, Nov 17 · 8–10 AM",
    "on_the_way" => "Who's on the way, like “Marcus and Dee are on the way” (or your business name)",
    "arrival_time" => "When they'll arrive, like “about 11:15 am”",
    "document_number" => "The quote or invoice number",
    "document_title" => "The quote or invoice title",
    "signer_name" => "The name the client signed with",
    "next_steps" => "Your “what happens next” text (Settings → Documents)",
    "link" => "The link to the client's page (the button is always there too)"
  }.freeze

  # The editable messages and their defaults: the same words the product sends without a
  # template. For quote and invoice emails the body is the note the send form starts with.
  DEFINITIONS = [
    Definition.new("request_received", "{{business_name}} received your request",
                   "Thanks for your request\n\n{{business_name}} has it and will be in touch soon.",
                   %w[client_first_name client_name business_name], "When a client sends your request form."),
    Definition.new("quote_sent", "Quote {{quote_number}} from {{business_name}}: {{quote_title}}",
                   "Hi {{client_first_name}},\n\nThanks for the chance to quote this work. You can see all the details with the button below. " \
                   "The PDF is attached too.\n\nAny questions, just reply to this email.\n\n{{your_name}}",
                   %w[client_first_name client_name business_name your_name quote_number quote_title total valid_until],
                   "Fills the send form, below the quote's own Message to client if it has one; you can still change it for each quote."),
    Definition.new("quote_approved", "You approved quote {{quote_number}} from {{business_name}}",
                   "Thanks, {{signer_name}}. You're all set.\n\n{{next_steps}}",
                   %w[client_first_name client_name signer_name business_name quote_number quote_title total next_steps link],
                   "When a client approves a quote. The approved PDF is attached."),
    Definition.new("visit_scheduled", "Visit booked: {{visit_window}}",
                   "Hi {{client_name}},\n\nYour visit is booked. We'll see you then.",
                   %w[client_first_name client_name business_name visit_window], "When you book one visit. Booking several at once sends the standard wording."),
    Definition.new("visit_changed", "Visit moved to {{visit_window}}",
                   "Hi {{client_name}},\n\nYour visit has moved. Here's when we'll be there now.",
                   %w[client_first_name client_name business_name visit_window], "When you move one visit. Several changes at once send the standard wording."),
    Definition.new("visit_cancelled", "Visit cancelled: {{visit_window}}",
                   "Hi {{client_name}},\n\nYour visit is cancelled. Get in touch if you'd like to book another time.",
                   %w[client_first_name client_name business_name visit_window], "When you cancel one visit. Several at once send the standard wording."),
    Definition.new("visit_reminder", "Reminder: your visit tomorrow, {{visit_window}}",
                   "Hi {{client_name}},\n\nA reminder that {{business_name}} is coming tomorrow.",
                   %w[client_first_name client_name business_name visit_window], "The day before a visit."),
    Definition.new("visit_on_the_way", "{{on_the_way}}, arriving {{arrival_time}}",
                   "Hi {{client_name}},\n\nWe're on our way to you.",
                   %w[client_first_name client_name business_name visit_window on_the_way arrival_time], "When someone going taps On my way (Settings → Messages turns it on)."),
    Definition.new("visit_on_the_way_update", "Updated arrival time: {{arrival_time}}",
                   "Hi {{client_name}},\n\nOur arrival time has changed.",
                   %w[client_first_name client_name business_name visit_window on_the_way arrival_time], "When the arrival time changes by 10 minutes or more."),
    Definition.new("invoice_sent", "Invoice {{invoice_number}} from {{business_name}}: {{invoice_title}}",
                   "Hi {{client_first_name}},\n\nThanks for your business. Your invoice is ready: you can see the details with the button below, " \
                   "and the PDF is attached.\n\nAny questions, just reply to this email.\n\n{{your_name}}",
                   %w[client_first_name client_name business_name your_name invoice_number invoice_title total balance due_date],
                   "Fills the send form, below the invoice's own Message to client if it has one; you can still change it for each invoice. " \
                   "Sending a revised invoice uses the standard note."),
    Definition.new("payment_receipt", "Receipt for invoice {{invoice_number}} from {{business_name}}",
                   "Thank you. We've received your payment.",
                   %w[client_first_name client_name business_name invoice_number invoice_title balance link], "When a payment is recorded and you choose to send a receipt.")
  ].index_by(&:kind).freeze

  # A business's own templates work for quotes and invoices alike, so their placeholders are
  # about "the document".
  CUSTOM_PLACEHOLDERS = %w[client_first_name client_name business_name your_name document_number document_title total].freeze
  MAX_CUSTOM = 50

  # Filled in for the preview, and for checking a template renders.
  SAMPLE = {
    "client_first_name" => "Maria", "client_name" => "Maria Lopez", "your_name" => "Dana",
    "quote_number" => "Q-1041", "quote_title" => "Service call", "invoice_number" => "INV-2210", "invoice_title" => "Service call",
    "total" => "$1,250.00", "document_number" => "Q-1041", "document_title" => "Service call", "balance" => "$450.00", "valid_until" => "Dec 19, 2026", "due_date" => "Dec 3, 2026",
    "visit_window" => "Tue, Nov 17 · 8–10 AM", "on_the_way" => "Marcus is on the way", "arrival_time" => "about 11:15 am", "signer_name" => "Maria Lopez", "link" => "https://getshadetree.com/c/…"
  }.freeze

  PLACEHOLDER = /\{\{\s*([a-z_]+)\s*\}\}/
  EMPTY = "\u0000" # where an empty placeholder was, while tidying a subject
  SEPARATOR = /[\s:·–—|,-]/
  MARKUP = %r{<\s*(?:/?\s*[a-z][a-z0-9-]*[\s/>]|[!?])}i # tag-like: "<b>", "</p>", "<img ", "<!--"; not "call you <soon"

  belongs_to :updated_by, class_name: "User", optional: true

  normalizes :subject, with: ->(text) { text.to_s.squish }
  normalizes :body, with: ->(text) { text.to_s.gsub("\r\n", "\n").gsub(/\n{3,}/, "\n\n").strip }
  normalizes :name, with: ->(name) { name.to_s.squish }

  validates :kind, inclusion: { in: DEFINITIONS.keys }, uniqueness: { scope: :business_id }, allow_nil: true
  validates :name, presence: true, length: { maximum: 80 }, if: :custom?
  validates :name, uniqueness: { scope: :business_id, case_sensitive: false, message: "is already one of your templates" }, if: :custom?, on: %i[create update]
  validate :custom_limit, on: :create, if: :custom?
  validates :subject, presence: true, length: { maximum: 200 }
  validates :body, presence: true, length: { maximum: 5_000 }
  validate :known_placeholders, :closed_placeholders, :no_markup

  scope :custom, -> { where(kind: nil).order(:name) }

  def self.definition(kind) = DEFINITIONS.fetch(kind.to_s)
  def self.for_kind(kind) = find_by(kind: kind.to_s)

  # Placeholders filled in; an unknown or empty one becomes nothing. A greeting whose name came
  # out empty ("Hi {{client_first_name}}," with no name) reads "Hello," (#588); the business's own
  # words around it are never rewritten ("Hey, thanks" stays). A name that already ends a sentence
  # (".", "!", "?" or "…", as FormattingHelper.sentence_end) doesn't get a full stop after it:
  # "Thanks for choosing {{business_name}}." with "Greenline Lawn Co." reads "…Lawn Co.", not
  # "Co.." (#486); an ellipsis after it ("{{x}}...") is left alone.
  def self.render(text, values)
    text.to_s.gsub(EMPTY_GREETING) { values[Regexp.last_match(1)].to_s.strip.empty? ? "Hello," : Regexp.last_match(0) }
        .gsub(PLACEHOLDER_AND_STOP) do
          value, stop = values[Regexp.last_match(1)].to_s, Regexp.last_match(2).to_s
          stop.present? && FormattingHelper.ends_sentence?(value) ? value : value + stop
        end
  end

  PLACEHOLDER_AND_STOP = /#{PLACEHOLDER}(\.(?!\.))?/

  EMPTY_GREETING = /^(?:Hi|Hello|Hey|Dear)[ \t]*\{\{\s*(client_(?:first_)?name)\s*\}\}[ \t]*,/

  # #488: the quote's or invoice's own "Message to client", in the wording the send form starts
  # with (the usual or a template), so the note the owner wrote is in the email. #651: after the
  # wording's greeting ("Hi Kevin,"), else above it.
  def self.with_note(note, text)
    note = note.to_s.gsub("\r\n", "\n").strip.presence or return text
    greeting = text.to_s[GREETING_LINE] or return [ note, text ].compact.join("\n\n")
    "#{greeting.rstrip}\n\n#{note}\n\n#{text.delete_prefix(greeting)}"
  end

  GREETING_LINE = /\A[ \t]*(?:Hi|Hello|Hey|Dear|Hola)\b[^\n]{0,80}[,!:][ \t]*\n+/i

  # A subject is one line, and an empty placeholder takes the separator before it and any
  # brackets around it with it: "{{quote_number}}: {{quote_title}} ({{total}})" with no title is
  # "Q-1 ($129.00)", not "Q-1: ($129.00)" (#501).
  def self.render_subject(text, values)
    text.to_s.gsub(PLACEHOLDER) { values[Regexp.last_match(1)].to_s.delete(EMPTY).presence || EMPTY }
        .gsub(/#{SEPARATOR}*[(\[]\s*#{EMPTY}\s*[)\]]/o, "").gsub(/([(\[])\s*#{EMPTY}#{SEPARATOR}*/o, '\1')
        .sub(/\A(?:#{SEPARATOR}|#{EMPTY})*#{EMPTY}#{SEPARATOR}*/o, "").gsub(/#{SEPARATOR}*#{EMPTY}/o, "") # "-5% off" stays
        .squish.sub(/#{SEPARATOR}+\z/o, "")
  end

  def custom? = kind.nil?
  def definition = self.class.definition(kind)
  def placeholders = custom? ? CUSTOM_PLACEHOLDERS : definition.placeholders
  def label = custom? ? name : EmailCatalog.find(kind).name

  # What it would say with sample values (and the business's real name and next steps).
  # values: a real record's (MessageTemplate::Values), in place of the samples.
  def preview(business, values: nil)
    values ||= SAMPLE.merge("business_name" => business.name, "next_steps" => business.quote_next_steps)
    [ self.class.render_subject(subject, values), self.class.render(body, values) ]
  end

  # #580: web links typed into the template that don't point at Shadetree (the business's own
  # client links and pages are added by placeholders and the email's button). Not refused: shown
  # to operators, as a fake "Pay now" link would be.
  URL = %r{(?:https?://|www\.)[^\s<>"']+}i
  before_save { self.offsite_links = self.class.offsite_links("#{subject} #{body}") }
  scope :with_offsite_links, -> { where("jsonb_array_length(offsite_links) > 0") }

  # Flagged until an operator marks these exact links reviewed.
  def links_digest = Digest::SHA256.hexdigest(offsite_links.to_a.join("\n"))
  def links_flagged? = offsite_links.present? && links_reviewed_digest != links_digest

  def self.offsite_links(text)
    own = PdfDocument.url_options[:host].to_s.downcase
    text.to_s.scan(URL).uniq.reject do |url|
      host = URI.parse(url.start_with?("www.") ? "https://#{url}" : url).host.to_s.downcase
      host == own || host.end_with?(".#{own}")
    rescue URI::InvalidURIError
      false
    end
  end

  private

  def known_placeholders
    return unless custom? || DEFINITIONS.key?(kind)

    unknown = (subject.to_s.scan(PLACEHOLDER) + body.to_s.scan(PLACEHOLDER)).flatten.uniq - placeholders
    errors.add(:base, "#{unknown.map { "{{#{_1}}}" }.to_sentence} #{unknown.one? ? "isn't a placeholder" : "aren't placeholders"} for this message.") if unknown.any?
  end

  # #501: "{{client_name" or "client_name}}" would go out as typed.
  def closed_placeholders
    return unless [ subject, body ].any? { _1.to_s.gsub(PLACEHOLDER, "").match?(/\{\{|\}\}/) }

    errors.add(:base, "Check the curly brackets: each placeholder needs two on each side, like {{client_first_name}}.")
  end

  def custom_limit
    errors.add(:base, "You can keep up to #{MAX_CUSTOM} templates of your own.") if self.class.custom.count >= MAX_CUSTOM
  end

  def no_markup
    errors.add(:base, "Write plain text: HTML and code can't be used in an email template.") if [ subject, body ].any? { _1.to_s.match?(MARKUP) }
  end
end
