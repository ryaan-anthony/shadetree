# INS-02: a business's data, downloadable at any time on any plan. Each download is logged
# here (who, what, when); a full-account export (part 2) is built in the background.
class DataExport < ApplicationRecord
  include BusinessOwned

  STATUSES = %w[building ready failed expired].freeze

  belongs_to :requested_by, class_name: "User", optional: true
  has_many_attached :files # the full export's zip (in parts if it's big), until it expires

  LINK_LASTS = 7.days
  STALE_AFTER = 30.minutes # a build that hasn't moved this long was stopped (a deploy) and won't finish

  validates :status, inclusion: { in: STATUSES }
  validates :kind, inclusion: { in: ->(_) { TABLES.keys + %w[full full_download client_erased] } }

  scope :newest_first, -> { order(created_at: :desc, id: :desc) }

  money = Table.method(:money)
  name_of = ->(user) { user&.full_name }
  # "State 6.25%: 15.00; County 1%: 2.40", from the document's own tax calculation.
  taxes_of = ->(doc) { (doc.is_a?(Pricing::DocumentTotals) ? doc : doc.totals).taxes.map { "#{_1.rate.name} #{_1.rate.percent.to_d.to_s("F").delete_suffix(".0")}%: #{_1.amount}" } }
  line_total = ->(item, currency) { Pricing::DocumentTotals.new(currency:, lines: [ item.to_pricing([]) ]).lines.first.then { [ _1.discount.to_s, _1.subtotal.to_s ] } }
  lines = lambda do |parent_name, number_header|
    proc do
      column(number_header) { _1.public_send(parent_name).number }
      column("Position", number: true, &:position)
      column("Item", &:name)
      column("Description", &:description)
      column("Quantity", number: true) { _1.quantity&.to_s("F") }
      column("Unit", &:unit)
      column("Unit price", number: true) { money.(_1.unit_price_cents, _1.public_send(parent_name).currency) }
      column("Taxable", &:taxable)
      column("Line discount", number: true) { line_total.(_1, _1.public_send(parent_name).currency).first }
      column("Line total", number: true) { line_total.(_1, _1.public_send(parent_name).currency).last }
    end
  end
  notes = lambda do |parent_header, &parent|
    proc do
      column(parent_header, &parent)
      column("Written", &:created_at)
      column("By") { name_of.(_1.user) }
      column("Note", &:body)
    end
  end

  TABLES = [
    Table.new("clients", "Clients", "One row per client, with their emails and phones.", scope: -> { Client.includes(:contact_methods) }) do
      column("Client ID", &:uid)
      column("Name", &:display_name)
      column("Company", &:company_name)
      column("Emails") { |c| c.contact_methods.select(&:email?).map(&:value) }
      column("Phones") { |c| c.contact_methods.select(&:phone?).map(&:value) }
      column("Tags", &:tags)
      column("Tax exempt", &:tax_exempt)
      column("Notes", &:notes)
      column("Archived at", &:archived_at)
      column("Created", &:created_at)
      column("Invoices go to") { |c| c.contact_methods.find { _1.email? && _1.send_invoices }&.value } # #656
    end,
    Table.new("properties", "Properties", "Client addresses; one client can have several.", scope: -> { Property.includes(:client) }, cursor: %i[client_id position id]) do
      column("Property ID", &:uid)
      column("Client ID") { _1.client.uid }
      column("Client") { _1.client.display_name }
      column("Label", &:label)
      column("Address line 1", &:address_line1)
      column("Address line 2", &:address_line2)
      column("City", &:city)
      column("State / province", &:region)
      column("Postal code", &:postal_code)
      column("Country", &:country)
      column("Billing address", &:billing)
      column("Access notes", &:access_notes)
    end,
    Table.new("locations", "Locations", "Your locations; the main one's details are your business profile's.", scope: -> { Location.all }) do
      column("Location ID", &:uid)
      column("Name", &:name)
      column("Main location", &:primary)
      column("Address") { _1.primary? ? nil : _1.address_lines.join(", ") }
      column("Phone", &:phone)
      column("Email", &:email)
      column("Time zone", &:timezone)
      column("Archived", &:archived_at)
    end,
    Table.new("requests", "Requests", "Requests for work from your form or added by your team.", scope: -> { ServiceRequest.includes(:client, :property, :location, follow_up: :user) }) do
      column("Request ID", &:uid)
      column("Number", &:number) # #591: R-0001, as said on the phone
      column("Received", &:created_at)
      column("Status", &:status)
      column("Source", &:source)
      column("Client ID") { _1.client&.uid }
      column("Client") { _1.client&.display_name }
      column("Contact name", &:contact_name)
      column("Contact email", &:contact_email)
      column("Contact phone", &:contact_phone)
      column("Services") { |r| Array(r.services).map { _1.is_a?(Hash) ? _1["name"] : _1 } }
      column("Timing", &:timing)
      column("Description", &:description)
      column("Property ID") { _1.property&.uid }
      column("Address given") { |r| r.address.is_a?(Hash) ? r.address.values_at("address_line1", "address_line2", "city", "region", "postal_code").compact_blank.join(", ") : nil }
      column("Location") { _1.location.name }
      column("Follow-up") { _1.follow_up&.kind_label } # CLI-07
      column("Assigned to") { _1.follow_up&.user&.full_name }
      column("Follow-up day") { _1.follow_up&.scheduled_on }
      column("Follow-up done") { _1.follow_up&.done_at } # JOB-06
    end,
    Table.new("quotes", "Quotes", "One row per quote, with its totals and taxes.", scope: -> { Quote.includes(:client, :property, :created_by, :line_items, :location) }) do
      column("Quote number", &:number)
      column("Client ID") { _1.client.uid }
      column("Client") { _1.client.display_name }
      column("Title", &:title)
      column("Status", &:status)
      column("Currency", &:currency)
      column("Subtotal", number: true) { money.(_1.subtotal_cents, _1.currency) }
      column("Discount", number: true) { money.(_1.discount_total_cents, _1.currency) }
      column("Tax", number: true) { money.(_1.tax_cents, _1.currency) }
      column("Total", number: true) { money.(_1.total_cents, _1.currency) }
      column("Expires", &:expires_on)
      column("Sent", &:sent_at)
      column("Created", &:created_at)
      column("Created by") { name_of.(_1.created_by) }
      column("Property ID") { _1.property&.uid }
      column("Taxes") { taxes_of.(_1) }
      column("Prices include tax", &:prices_include_tax)
      column("Internal notes", &:internal_notes)
      column("Location") { _1.location.name }
      column("Closed", &:closed_at) # QTE-09
      column("PO / reference", &:po_reference) # #656
    end,
    Table.new("quote_lines", "Quote line items", "Each line on each quote.", scope: -> { QuoteLineItem.includes(:quote) }, cursor: %i[quote_id position id]) do
      instance_exec(&lines.("quote", "Quote number"))
      column("In jobs", number: true) { _1.claimed_quantity.to_d.to_s("F") } # JOB-09
      column("Not going ahead", number: true) { _1.not_going_ahead_quantity.to_d.to_s("F") } # QTE-09
      column("Not going ahead note", &:not_going_ahead_note)
    end,
    # QTE-05: each client answer with its evidence; the IP address is here, not on any page (QA #274).
    Table.new("quote_responses", "Quote responses", "Each approval, decline and change request, with who gave it and its evidence.",
              scope: -> { QuoteResponse.includes(:quote, :recorded_by, :change_order) }, cursor: %i[quote_id id]) do
      column("Quote number") { _1.quote.number }
      column("Revision", number: true, &:revision)
      column("Response", &:label)
      column("Answered at", &:created_at)
      column("Signed by", &:signer_name)
      column("Message", &:message)
      column("Recorded by") { name_of.(_1.recorded_by) }
      column("Copy sent to", &:email)
      column("Device", &:device)
      column("IP address", &:ip_address)
      column("Browser", &:user_agent)
      column("Quote version", number: true, &:quote_version)
      column("Reference") { _1.approved? ? _1.reference : nil }
      column("Change order", number: true) { _1.change_order&.number } # QTE-10
    end,
    # QTE-10: each change to an approved quote, what it changed and where it stands.
    Table.new("quote_change_orders", "Change orders", "Each change to an approved quote: what it changed, its totals and where it stands.",
              scope: -> { QuoteChangeOrder.includes(:quote, :job, :line_items) }, cursor: %i[quote_id number]) do
      column("Quote number") { _1.quote.number }
      column("Change order", number: true, &:number)
      column("Kind") { _1.work_done? ? "Extra work done" : "Change" }
      column("For job") { _1.job&.number }
      column("Status", &:status_label)
      column("Changes") { _1.summary.join("; ") }
      column("Total before", number: true) { money.(_1.before_total_cents, _1.currency) }
      column("Total after", number: true) { money.(_1.total_cents, _1.currency) }
      column("Note for the client", &:message)
      column("Sent at", &:sent_at)
      column("Valid until", &:expires_on)
      column("Applied at", &:applied_at)
    end,
    # #507: a quote's jobs' Taxes are worked out together, once per batch, as their cached totals are.
    Table.new("jobs", "Jobs", "One row per job, with its totals.", scope: -> { Job.includes(:client, :property, :quote, :line_items, :location) },
                                                                   batch: Job.method(:preload_export_totals)) do
      column("Job number", &:number)
      column("Client ID") { _1.client.uid }
      column("Client") { _1.client.display_name }
      column("Title", &:title)
      column("Status", &:status)
      column("From quote") { _1.quote&.number }
      column("Currency", &:currency)
      column("Total", number: true) { money.(_1.total_cents, _1.currency) }
      column("Created", &:created_at)
      column("Completed", &:completed_at)
      column("Cancelled", &:cancelled_at)
      column("Cancel reason", &:cancel_reason)
      column("Property ID") { _1.property&.uid }
      column("Subtotal", number: true) { money.(_1.subtotal_cents, _1.currency) }
      column("Discount", number: true) { money.(_1.discount_total_cents, _1.currency) }
      column("Tax", number: true) { money.(_1.tax_cents, _1.currency) }
      column("Taxes") { taxes_of.(_1.export_totals) }
      column("Instructions", &:instructions)
      column("Internal notes", &:internal_notes)
      column("Location") { _1.location.name }
      column("PO / reference", &:po_reference) # #656
    end,
    Table.new("job_lines", "Job line items", "Each line on each job.", scope: -> { JobLineItem.includes(:job, claim: :quote_line_item) }, cursor: %i[job_id position id]) do
      instance_exec(&lines.("job", "Job number"))
      # JOB-09: the quote line it does (by position, as quote_lines lists it) and how much of it the job holds.
      column("Quote line position", number: true) { _1.claim&.quote_line_item&.position }
      column("Claimed from quote", number: true) { _1.claim&.quantity&.to_d&.to_s("F") }
      column("Needs a price", &:price_pending)
    end,
    # JOB-09: who holds each quote line's work: a job (with or without its own line) or, billed
    # straight from the quote, an invoice line; and whether the claim is live.
    Table.new("job_claims", "Quote work in jobs", "How much of each quote line each job holds, or an invoice billed straight from the quote.",
              scope: -> { JobClaim.includes(:job, :job_line_item, quote_line_item: :quote, invoice_line_item: :invoice) }, cursor: %i[quote_line_item_id id]) do
      column("Quote number") { _1.quote_line_item.quote.number }
      column("Quote line position", number: true) { _1.quote_line_item.position }
      column("Item") { _1.quote_line_item.name }
      column("Job number") { _1.job&.number }
      column("Job line position", number: true) { _1.job_line_item&.position }
      column("Invoice number") { _1.invoice_line_item&.invoice&.number }
      column("Quantity", number: true) { _1.quantity.to_d.to_s("F") }
      column("Live") { _1.job ? _1.job.status != "cancelled" : !_1.invoice_line_item&.invoice&.void? }
    end,
    # JOB-09: every entry of the work log: who did what on which line, from which visit.
    Table.new("work_log", "Work log", "What each person logged on each job line, from which visit; a correction is another row.",
              scope: -> { WorkEntry.includes(:job, :job_line_item, :visit, :user, :recorded_by) }) do
      column("Job number") { _1.job.number }
      column("Item", &:item_name) # kept when the line is removed
      column("Visit ID") { _1.visit&.uid }
      column("Done by") { name_of.(_1.user) }
      column("Quantity", number: true) { _1.quantity.to_d.to_s("F") }
      column("Source", &:source)
      column("Logged by") { name_of.(_1.recorded_by) }
      column("Logged at", &:created_at)
    end,
    # JOB-11: every time entry, kept ones and removed ones, with how many changes it had.
    Table.new("time_entries", "Time tracked", "Each stretch of time someone tracked or typed on a visit; removed ones are kept and marked.",
              scope: -> { TimeEntry.includes(:job, :job_line_item, :visit, :user, :changes_made) }) do
      column("Job number") { _1.job.number }
      column("Visit ID") { _1.visit.uid }
      column("Person") { name_of.(_1.user) }
      column("Item") { _1.job_line_item&.name }
      column("Started", &:started_at)
      column("Stopped", &:stopped_at)
      column("Minutes", number: true) { (_1.seconds / 60) if _1.stopped_at }
      column("Source", &:source)
      column("Check this time", &:check_time)
      column("Recorded offline", &:offline)
      column("Removed", &:removed_at)
      column("Changes", number: true) { _1.changes_made.size }
    end,
    Table.new("visits", "Visits", "Each scheduled visit, by date, with who was on it.", scope: -> { Visit.includes(:assignees, job: :client) }, cursor: %i[scheduled_on id]) do
      column("Visit ID", &:uid)
      column("Job number") { _1.job.number }
      column("Date", &:scheduled_on)
      column("Timing", &:timing)
      column("Starts", &:starts_at)
      column("Duration (minutes)", number: true, &:duration_minutes)
      column("Status", &:status)
      column("Crew") { |v| v.assignees.map(&:full_name) }
      column("Instructions", &:instructions)
      column("Completed", &:completed_at)
      column("Window ends", &:window_ends_at)
      column("Client") { _1.job.client.display_name }
      column("Cancelled", &:cancelled_at)
      column("Cancel reason", &:cancel_reason)
    end,
    Table.new("invoices", "Invoices", "One row per invoice, with totals, taxes and what's been paid.", scope: -> { Invoice.includes(:client, :property, :job, :quote, :jobs, :line_items, :location, :deposit_invoice, credits: :source_invoice) }) do
      column("Invoice number", &:number)
      column("Client ID") { _1.client.uid }
      column("Client") { _1.client.display_name }
      column("Title", &:title)
      column("Status", &:status)
      column("From job") { _1.job&.number }
      column("Currency", &:currency)
      column("Subtotal", number: true) { money.(_1.subtotal_cents, _1.currency) }
      column("Discount", number: true) { money.(_1.discount_total_cents, _1.currency) }
      column("Tax", number: true) { money.(_1.tax_cents, _1.currency) }
      column("Total", number: true) { money.(_1.total_cents, _1.currency) }
      column("Paid", number: true) { money.(_1.amount_paid_cents, _1.currency) }
      column("Refunded", number: true) { money.(_1.amount_refunded_cents, _1.currency) } # PAY-09
      column("Credited for refunds owed back", number: true) { money.(_1.refund_credit_cents, _1.currency) }
      column("Refunds to review", number: true) { money.(_1.refund_review_cents, _1.currency) }
      column("Balance", number: true) { money.(_1.total_cents.to_i - _1.covered_cents, _1.currency) } # PAY-07: a deposit applied is settled
      column("Issued", &:issued_on)
      column("Due", &:due_on)
      column("Sent", &:sent_at)
      column("Paid in full", &:paid_at)
      column("Voided", &:voided_at)
      column("Property ID") { _1.property&.uid }
      column("Taxes") { taxes_of.(_1) }
      column("Prices include tax", &:prices_include_tax)
      column("Payment terms", &:terms_label) # in words, as clients see them (owner, 2026-11-22)
      column("Void reason", &:void_reason)
      column("Internal notes", &:internal_notes)
      column("Location") { _1.location.name }
      # PAY-06: the quote it bills and every job (a quote's invoice can bill several).
      column("From quote") { _1.quote&.number }
      column("Jobs") { _1.jobs.map(&:number).join(", ") }
      # PAY-08: progress or work, its share of the quote's fixed discount, and what it credits
      # before tax for progress billed earlier (and on which invoices).
      column("Kind", &:kind)
      column("Quote discount share", number: true) { money.(_1.quote_discount_share_cents, _1.currency) }
      column("Credits before tax", number: true) { money.(_1.credits.select(&:pre_tax?).sum(&:amount_cents), _1.currency) }
      column("Credits from") { _1.credits.select(&:pre_tax?).map { |credit| credit.source_invoice.number }.uniq.join(", ") }
      # PAY-07: deposits (Kind "deposit"; a refunded one billed back is "take_back", naming its
      # deposit), and the deposits a work invoice applied after tax and took back.
      column("Deposits applied", number: true) { money.(_1.credits.select { |credit| credit.kind == "deposit" }.sum(&:amount_cents), _1.currency) }
      column("Deposits applied from") { _1.credits.select { |credit| credit.kind == "deposit" }.map { |credit| credit.source_invoice.number }.uniq.join(", ") }
      column("Deposits taken back", number: true) { money.(_1.credits.select(&:take_back?).sum(&:amount_cents), _1.currency) }
      column("Takes back deposit") { _1.deposit_invoice&.number }
      column("PO / reference", &:po_reference) # #656
    end,
    Table.new("invoice_lines", "Invoice line items", "Each line on each invoice.", scope: -> { InvoiceLineItem.includes(:invoice, job_line_item: :job, quote_line_item: :quote) },
              cursor: %i[invoice_id position id]) do
      instance_exec(&lines.("invoice", "Invoice number"))
      # PAY-06: what it bills (a job line, by its job and position, and the quote line, by its quote and
      # position, as job_lines and quote_lines list them) and whether it's that line's final bill.
      column("Job number") { _1.job_line_item&.job&.number }
      column("Job line position", number: true) { _1.job_line_item&.position }
      column("Quote number") { _1.quote_line_item&.quote&.number }
      column("Quote line position", number: true) { _1.quote_line_item&.position }
      column("Final bill", &:final)
      column("Discount share", number: true) { money.(_1.discount_share_cents, _1.invoice.currency) } # PAY-08
    end,
    Table.new("payments", "Payments", "Each payment recorded against an invoice, by date received.", scope: -> { Payment.includes(:invoice, :recorded_by) }, cursor: %i[received_on id]) do
      column("Payment ID", &:uid)
      column("Invoice number") { _1.invoice.number }
      column("Received", &:received_on)
      column("Amount", number: true) { money.(_1.amount_cents, _1.currency) }
      column("Currency", &:currency)
      column("Method", &:payment_method)
      column("Source", &:source)
      column("Reference", &:reference)
      column("Refunded", number: true) { money.(_1.refunded_cents, _1.currency) } # PAY-04
      column("Dispute") { Payment::DISPUTE_STATUSES[_1.dispute_status] }
      column("Note", &:note)
      column("Recorded by") { name_of.(_1.recorded_by) }
    end,
    # PAY-09: each refund, and what it was decided to be for (its decisions that stand).
    Table.new("refunds", "Refunds", "Each refund on a payment, and what it was for.", scope: -> { Refund.includes(:invoice, :payment, :recorded_by, decisions: :decided_by) }, cursor: %i[refunded_on id]) do
      column("Refund ID", &:uid)
      column("Payment ID") { _1.payment.uid }
      column("Invoice number") { _1.invoice.number }
      column("Refunded", &:refunded_on)
      column("Amount", number: true) { money.(_1.amount_cents, _1.currency) }
      column("Currency", &:currency)
      column("Source", &:source)
      column("What it was for") { |refund| refund.live_decisions.map { |decision| "#{decision.label}: #{money.(decision.amount_cents, refund.currency)}" }.join("; ") }
      column("Decided by") { |refund| refund.live_decisions.map { name_of.(_1.decided_by) }.uniq.join("; ") }
      column("Didn't go through", &:failed_at)
      column("Reason", &:reason)
      column("Recorded by") { name_of.(_1.recorded_by) }
    end,
    Table.new("client_notes", "Client notes", "Notes your team wrote on clients' timelines.", scope: -> { ClientNote.includes(:client, :user) }, &notes.("Client ID") { _1.client.uid }),
    Table.new("request_notes", "Request notes", "Notes your team wrote on requests.", scope: -> { ServiceRequestNote.includes(:service_request, :user) }, &notes.("Request ID") { _1.service_request.uid }),
    Table.new("visit_notes", "Visit notes", "Notes your team wrote on visits.", scope: -> { VisitNote.includes(:visit, :user) }, &notes.("Visit ID") { _1.visit.uid }),
    Table.new("texts_sent", "Texts sent", "Each text sent to a client, and what became of it.", scope: -> { TextMessage.from_a_business.where.not(client_id: nil).includes(:client, :sent_by) }) do
      column("Client ID") { _1.client.uid }
      column("Client") { _1.client.display_name }
      column("Number", &:number)
      column("Kind") { TextKind.fetch(_1.kind).label }
      column("Text", &:body)
      column("Status") { |t| t.not_sent? ? "Not sent: #{t.reason_label}" : t.status.humanize }
      column("Written by") { _1.sent_by&.full_name }
      column("Created", &:created_at)
      column("Sent", &:sent_at)
    end,
    Table.new("texts_received", "Texts received", "Each text a client sent you.", scope: -> { IncomingText.where(business_id: Current.business.id, status: "received").where.not(client_id: nil).includes(:client) }) do
      column("Client ID") { _1.client.uid }
      column("Client") { _1.client.display_name }
      column("Number", &:number)
      column("Text", &:body)
      column("Received", &:received_at)
    end
  ].index_by(&:key).freeze

  def self.table(key) = TABLES.fetch(key.to_s)

  def self.tables = TABLES.values

  # NTF-08: the texts tables are listed for a business that has texts, or had.
  TEXTS = %w[texts_sent texts_received].freeze
  def self.tables_for(business) = TextConversation.shown?(business) ? tables : tables.reject { TEXTS.include?(_1.key) }

  # The keys of the tables this business has any rows in, in one query of EXISTS checks (one per
  # table, each stopping at its first row), so Your data can say "Nothing yet" instead of offering
  # an empty file. Uses each table's own scope, so it's this business's rows only.
  def self.tables_with_rows
    checks = tables.map do |table|
      first_row = table.records.unscope(:includes, :order, :select).select(Arel.sql("1")).limit(1).arel
      Arel::Nodes::As.new(Arel::Nodes::Exists.new(first_row), Arel::Nodes::SqlLiteral.new(connection.quote_column_name(table.key)))
    end
    row = connection.select_one(Arel::SelectManager.new.project(*checks))
    row.filter_map { |key, value| key if ActiveModel::Type::Boolean.new.cast(value) }.to_set
  end

  # Logs a CSV download; returns [csv, filename].
  def self.download!(key, by:)
    csv, count = table(key).generate
    create!(kind: key.to_s, requested_by: by, requested_by_email: by.email, rows_count: count)
    [ csv, "#{Current.business.handle.presence || "shadetree"}-#{key}-#{Current.business.today.iso8601}.csv" ]
  end

  def label = { "full" => "Everything (zip)", "full_download" => "Downloaded everything (zip)", "client_erased" => "Erased a client's details" }[kind] || self.class.table(kind).label

  STATUSES.each { |status| define_method(:"#{status}?") { self.status == status } }

  # Starts a full export in the background, or returns the one already being built. A build that
  # stopped moving (its worker was stopped) is marked failed, so it can't block a new one.
  def self.request_full!(by:)
    export = transaction do
      Current.business.lock!
      where(kind: "full", status: "building").find_each { _1.give_up_if_stale! }
      where(kind: "full", status: "building").first ||
        create!(kind: "full", status: "building", requested_by: by, requested_by_email: by.email).tap { _1.instance_variable_set(:@new, true) }
    end
    DataExportJob.perform_later(export.id, export.business_id) if export.instance_variable_get(:@new) # after commit, so the job finds it
    export
  end

  def stale? = building? && updated_at < STALE_AFTER.ago

  def give_up_if_stale!
    update!(status: "failed", failure_reason: "It stopped partway. Make a new one.") if stale?
  end

  def downloadable? = ready? && files.attached? && expires_at&.future?

  def parts = files.attachments.sort_by { _1.blob.filename.to_s }

  # Builds the zip, in parts if it's big (DataExportJob, inside the business), and tells whoever
  # asked. It touches the export as it goes, so a stopped build is noticed (stale?).
  def build!
    base = "#{business.handle.presence || "shadetree"}-everything-#{business.today.iso8601}"
    count = Archive.new(business, heartbeat: -> { touch }).write_parts do |number, io|
      files.attach(io:, filename: "#{base}-part-#{number}.zip", content_type: "application/zip", key: StoragePurge.key(:exports))
    end
    update!(status: "ready", rows_count: count, expires_at: LINK_LASTS.from_now, failure_reason: nil)
    notify("Your data export is ready to download, until #{expires_at.in_time_zone(business.time_zone).to_date.to_fs(:long)}.")
  rescue Archive::TooLarge, ZipWriter::TooLarge => error
    fail_with("#{error.message} Download the spreadsheets one at a time instead.")
  rescue StandardError => error
    Rails.error.report(error, context: { data_export: id })
    fail_with("Something went wrong. Try again in a while; we've been told about the problem.")
  end

  # Records that someone downloaded a full export (who, when).
  def log_download!(by:) = self.class.create!(kind: "full_download", requested_by: by, requested_by_email: by.email, rows_count: nil)

  # The zip is removed once the link expires (PruneDataExportsJob).
  def expire! = (files.purge_later; update!(status: "expired"))

  private

  def fail_with(reason)
    files.purge_later if files.attached?
    update!(status: "failed", failure_reason: reason)
    notify("Your data export couldn't be made: #{reason}")
  end

  def notify(title)
    return unless requested_by

    NotificationType.deliver("data_export_ready", business:, to: [ requested_by ], subject: self, title:,
                             path: Rails.application.routes.url_helpers.admin_data_exports_path)
  end
end
