# An invoice for a client (PAY-01): made from a job (its items), from an approved quote, or from
# scratch. It prices exactly like a quote (PricedDocument, BuiltDocument and DocumentLine are
# shared, PLT-08) and adds what billing needs: an issue date, payment terms and the due date
# they give, and the amount paid so far.
#
# Statuses: draft → sent (PAY-02) → partially_paid → paid (payments, PAY-04/PAY-05), or void.
# Overdue isn't a status: it's a sent or partly paid invoice whose due date has passed, for the
# business's today. Each change of status is recorded as an InvoiceEvent.
class Invoice < ApplicationRecord
  include BusinessOwned
  include AtLocation # CAT-07
  include LocationRepricing # CAT-08
  include PricedDocument
  include PoReference # #656
  include BuiltDocument
  include DocumentAttachments
  include HasPdf
  include SentDetails # #581
  include RevisionNotice # #582
  include EmailedDocument # QTE-04, PAY-02: delivery warnings
  include ScamWordingCheck
  checks_wording :message, :terms, where: -> { "invoice #{number}" } # #673
  include BillingCredits # PAY-08: progress invoices, credits and discount shares
  include DepositInvoice # PAY-07: deposits and take-backs
  include InvoiceRefunds # PAY-09: refunds, and what each was for

  STATUSES = %w[draft sent partially_paid paid void].freeze
  UNPAID_STATUSES = %w[draft sent partially_paid].freeze # #625: still open work, so its files are kept
  STATUS_LABELS = { "draft" => "Draft", "sent" => "Sent", "partially_paid" => "Partly paid", "paid" => "Paid", "void" => "Void" }.freeze
  # Unpaid and not void: what the business is still owed.
  OUTSTANDING = %w[sent partially_paid].freeze
  # #585: invoices still out for a client whose details were erased (INS-02): never voided for
  # the business, so they're flagged until it voids them or records a payment.
  scope :erased_unpaid, -> { where(status: OUTSTANDING, client_id: Client.where.not(erased_at: nil).select(:id)) }

  # Payment terms and the days they give; "custom" is a due date chosen on the invoice. #509: a
  # business's usual days that aren't listed are a choice of their own, "net_14" and the like
  # (owner, 2026-12-01), so a new invoice starts on its usual terms, not "A date you choose".
  TERMS = { "due_on_receipt" => 0, "net_7" => 7, "net_15" => 15, "net_30" => 30, "custom" => nil }.freeze
  # The terms in words (#289), for staff and, by the owner's call (2026-11-22), for clients on the
  # invoice page and PDF too.
  TERM_LABELS = { "due_on_receipt" => "Due on receipt", "net_7" => "Within 7 days", "net_15" => "Within 15 days",
                  "net_30" => "Within 30 days", "custom" => "A date you choose" }.freeze

  def self.term_days(terms) = TERMS.fetch(terms) { terms.to_s[/\Anet_([1-9]\d{0,2})\z/, 1]&.to_i&.then { _1 if _1 <= 365 } }
  def self.terms_for(days) = TERMS.key(days) || "net_#{days}"

  def self.term_label(terms)
    TERM_LABELS.fetch(terms) { (days = term_days(terms)) && "Within #{days} #{"day".pluralize(days)}" }
  end

  # The listed terms plus any others asked for (the business's usual, the invoice's own), by days.
  def self.term_choices(*others)
    keys = (TERMS.keys.excluding("custom") | others.select { term_days(_1) }).sort_by { term_days(_1) }
    (keys + [ "custom" ]).map { [ term_label(_1), _1 ] }
  end

  belongs_to_business_record :client
  belongs_to_business_record :property, optional: true
  belongs_to_business_record :job, optional: true
  belongs_to_business_record :quote, optional: true
  belongs_to :created_by, class_name: "User", optional: true
  belongs_to :sent_by, class_name: "User", optional: true
  belongs_to :voided_by, class_name: "User", optional: true
  # JOB-09, PAY-06: a deleted draft frees the quote work it billed directly, before its lines go.
  before_destroy(prepend: true) { QuoteWork.release_direct!(JobClaim.where(invoice_line_item_id: line_items.select(:id))) }
  has_many :line_items, -> { order(:position, :id) }, class_name: "InvoiceLineItem", inverse_of: :invoice,
           dependent: :delete_all, autosave: true
  has_many :events, -> { order(:occurred_at, :id) }, class_name: "InvoiceEvent", inverse_of: :invoice, dependent: :delete_all
  has_many :revisions, -> { order(:number) }, class_name: "InvoiceRevision", inverse_of: :invoice, dependent: :delete_all
  has_many :payments, -> { chronological }, inverse_of: :invoice, dependent: :restrict_with_exception # PAY-05
  has_many :sends, -> { recent }, class_name: "InvoiceSend", inverse_of: :invoice, dependent: :delete_all
  has_many :email_messages, as: :related, dependent: :nullify
  # PAY-06: every job it bills (a quote's invoice can bill several); `job` is the first of them.
  has_many :invoice_jobs, inverse_of: :invoice, dependent: :delete_all
  has_many :jobs, -> { order(:id) }, through: :invoice_jobs
  after_save do
    next unless job_id && saved_change_to_job_id?

    invoice_jobs.find_or_create_by!(job_id:)
    association(:jobs).reset
  end

  normalizes :title, with: ->(value) { value.to_s.squish.presence }
  before_validation(on: :create) { self.po_reference ||= job&.po_reference || quote&.po_reference } # #656
  normalizes :message, :internal_notes, :terms, with: ->(value) { value.to_s.strip.presence }

  validates :number, presence: true
  validates :status, inclusion: { in: STATUSES }
  validate { errors.add(:payment_terms, :inclusion) unless payment_terms == "custom" || Invoice.term_days(payment_terms) }
  validates :issued_on, :due_on, presence: true
  validates :title, length: { maximum: 120 }
  validates :void_reason, length: { maximum: 200 }
  validates :message, :terms, :internal_notes, length: { maximum: 5_000 }
  validate { errors.add(:due_on, "can't be before the issue date") if due_on && issued_on && due_on < issued_on }
  validate :belongs_with_client

  # Prices copied or typed into a new invoice's lines need its currency before it's saved.
  after_initialize { self.currency ||= (business || Current.business)&.currency_code if new_record? }
  before_validation :assign_number_and_defaults, on: :create
  before_validation :apply_payment_terms
  # PAY-06: a draft's lines billing quote work change claims, so its save takes the quote's lock
  # before writing its own row (JOB-09's order: the quote first).
  before_validation(if: :changes_quote_work?) { QuoteWork.lock!(quote_id) } # the checks below read locked lines
  before_save(if: :changes_quote_work?) { QuoteWork.lock!(quote_id) }
  # Invoiced work can't be changed without first cancelling the invoice (owner, 2026-11-23): a sent
  # invoice's revision can't take off a line that bills work (lowering it frees nothing either), and
  # a line billed directly can't bill more than its claim can cover.
  validate :keeps_invoiced_work, if: -> { sent_at && association(:line_items).loaded? }
  validate :direct_lines_within_claims, if: -> { association(:line_items).loaded? }

  # A new draft for a client, with the business's defaults (terms, due date, taxes).
  class NotApproved < StandardError; end
  # #642: sending (or paid on the spot) would bill a quote job's line the client hasn't approved.
  class UnapprovedWork < ArgumentError; end

  def self.start(client:, property: nil, created_by: nil, location: nil)
    transaction { create!(client:, property: property || client.primary_property, created_by:, location:).tap { _1.record!(:created, by: created_by) } }
  end

  # PAY-01: the job's work, billed: its client, property, items, discount and taxes. The job's
  # quote (if any) is linked too. PAY-06 (WorkBilling): once completed, its unbilled lines as done.
  #
  # JOB-09: lines added on site without a price are priced by the office first.
  class Unpriced < StandardError; end

  def self.from_job!(job, by: nil, discount: nil) = WorkBilling.bill_job!(job, by:, discount:)

  # PAY-01: an approved quote, billed. PAY-06 (WorkBilling): its completed jobs' unbilled lines, or
  # with no jobs its own lines directly.
  def self.from_quote!(quote, by: nil, discount: nil) = WorkBilling.bill_quote!(quote, by:, discount:)

  def copy_pricing_from(document, lines: document.current_line_items)
    assign_attributes(tax_rates: document.tax_rates, prices_include_tax: document.prices_include_tax,
                      discount_kind: document.discount_kind, discount_percent: document.discount_percent,
                      discount_amount_cents: document.discount_amount_cents)
    sync_line_items(BuiltDocument.rows_from(lines))
  end

  def draft? = status == "draft"
  def void? = status == "void"
  def awaiting_client? = status.in?(%w[sent partially_paid])
  def paid? = status == "paid"
  def status_label = revising? ? "Revising" : STATUS_LABELS.fetch(status)
  # In words; a chosen date says how long it gives ("14 days after it's issued").
  def terms_label
    return Invoice.term_label(payment_terms) unless payment_terms == "custom" && issued_on && due_on

    days = (due_on - issued_on).to_i
    days.zero? ? "Due on receipt" : "#{days} #{"day".pluralize(days)} after it's issued"
  end

  # Drafts are edited freely, including a sent invoice reopened as its next revision. Once
  # anything is paid, an invoice can't be revised or voided (its items can't change).
  def editable? = draft?
  def payments? = amount_paid_cents.positive?

  # A sent invoice being revised: a draft again, as revision N+1, until it's sent again (PAY-02).
  def revising? = draft? && revision > 1

  def revisable? = status == "sent" && !payments? && refund_credit_cents.zero? && !refund_review? # PAY-09

  # PAY-02: a draft (or a revision being prepared) goes out once it has something to bill;
  # an unpaid sent invoice can be sent again. Paid and void ones aren't sent.
  def sendable? = status.in?(%w[draft sent partially_paid]) && line_items.any? && !client.erased?

  # The issue and due dates it goes out with. A draft first sent after its issue date is issued
  # today, its due date following its terms (a custom date keeps its distance from the issue
  # date, as in the builder), so an invoice never goes out already overdue. Revisions keep
  # their dates.
  def dates_when_sent(today = business.today)
    return [ issued_on, due_on ] if sent_at || issued_on.nil? || issued_on >= today

    due = payment_terms == "custom" ? due_on && due_on + (today - issued_on) : due_on_for(payment_terms, today)
    [ today, [ due, today ].compact.max ]
  end

  # Records a send by email or link. The first send of a draft, or of a revision, marks it
  # sent (who and when; the revision is now what the client has). Returns the InvoiceSend.
  def mark_sent!(by:, channel:, recipient: nil, cc: nil)
    transaction do
      lock_with_quote!
      raise ArgumentError, "Invoice #{number} can't be sent." unless sendable? && !client.erased? # INS-02
      refuse_unapproved_work! if draft? && !revising?

      if draft?
        issued, due = dates_when_sent
        update!(status: "sent", sent_at: Time.current, sent_by: by, issued_on: issued, due_on: due)
        UsageEvent.record!("invoice_sent", self, client:, at: sent_at) # #615: its client is served (a revision's send is already counted)
        Funnel.test_sent!("invoice") if client.test_client? && revision == 1 # #618
      end
      record!(:sent, by:, channel:, revision:)
      ClientEvent.record!(client, :invoice_sent, subject: self, by:, channel:, revision:) # CLI-05
      Funnel.reached!(business, :invoice_sent, client:) # #614
      QuoteWork.refresh!(quote_id, by:) if quote_id # QTE-09: work billed directly is done once it goes out
      apply_payments!(by:, nothing_due: true) if status == "sent" && nothing_due? # PAY-08: Paid at once
      rework_drafts! # PAY-08: the quote's other drafts credit what it now charges and leaves over-billed
      sends.create!(business:, user: by, channel:, recipient:, cc:, revision:)
    end
  end

  # #642 (D2): a draft that took a quote job's line before the client was asked about it (or before
  # this rule) doesn't bill it until they approve it. What a revision bills already went out.
  def refuse_unapproved_work!
    lines = line_items.select(&:job_line_item_id)
    held = QuoteChangeOrder.held_job_line_ids(lines.map(&:job_line_item_id), except_invoice: self)
    names = lines.select { held.include?(_1.job_line_item_id) }.map { _1.name.presence || "Item" }.uniq
    return if names.empty?

    raise UnapprovedWork, "#{names.to_sentence} #{names.one? ? "is" : "are"} work beyond the quote the client hasn't approved. " \
                         "Remove #{names.one? ? "it" : "them"} from this invoice, or ask the client with a change order first."
  end

  # Keeps what the client was sent as revision N and reopens the invoice as the draft of
  # revision N+1. Its link keeps working; PAY-02's client page says it's being updated.
  def revise!(by:)
    transaction do
      lock_with_quote!
      raise ArgumentError, "Invoice #{number} can't be revised: #{payments? ? "it has payments" : "only a sent invoice can"}." unless revisable?

      revisions.create!(business:, number: revision, snapshot:, status:, sent_at:, pdf_blob_id:, revised_by: by, created_at: Time.current)
      assign_attributes(status: "draft", revision: revision + 1, pdf_blob_id: nil, pdf_digest: nil)
      save!(validate: false)
      record!(:revised, by:, revision:)
      close_checkout_later # PAY-04: the client can't pay the old version meanwhile
    end
  end

  # Drops a revision being prepared: the invoice is again exactly what the client was sent
  # (lines, dates, terms, files and its PDF), and that revision's record is removed. Voiding a
  # revising invoice does this first, so the client never sees the unfinished edits.
  def discard_revision!(by:)
    transaction do
      lock_with_quote!
      raise ArgumentError, "Invoice #{number} isn't being revised." unless revising?

      previous = revisions.last
      check_discard_against_credits!(previous) # PAY-08
      restore_snapshot(previous.snapshot)
      # The lines first, while it's a draft: lines are only inserted on drafts (PAY-06). It can't
      # clash with another bill: a revision never frees invoiced work (owner, 2026-11-23).
      save!(validate: false)
      assign_attributes(status: previous.status, revision: previous.number, pdf_blob_id: previous.pdf_blob_id, pdf_digest: nil)
      save!(validate: false)
      previous.destroy!
      record!(:revision_discarded, by:, revision: previous.number + 1)
    end
  end

  # Cancels an invoice that went out, with a reason; it stays on record, numbered, as Void. A
  # draft that never went out is deleted instead, and one with payments can't be voided (record
  # the money back first, PAY-05). Void and reissue is how a sent invoice is corrected at launch.
  # PAY-08: progress credited on a later invoice that went out is voided after that one.
  def voidable? = !void? && sent_at.present? && !payments? && !credited_later?

  def void!(reason:, by:)
    reason = reason.to_s.squish
    raise ArgumentError, "Say why it's being voided." if reason.empty?

    transaction do
      lock_with_quote!
      discard_revision!(by:) if revising?
      # PAY-08: progress credited on a later invoice that went out stays until that one is voided.
      if credited_later? && (later = crediting_invoices.pluck(:number)).any?
        raise ArgumentError, "Invoice #{number} is credited on #{later.to_sentence}. Void #{later.one? ? "it" : "them"} first."
      end
      raise ArgumentError, "Invoice #{number} can't be voided#{" while it has payments" if payments?}." unless voidable?

      # Skips validation, as revise! does: an old row that no longer validates can still be voided.
      assign_attributes(status: "void", voided_at: Time.current, voided_by: by, void_reason: reason.first(200), refund_review_cents: 0) # PAY-09: nothing to decide
      save!(validate: false)
      QuoteWork.release_direct!(JobClaim.where(invoice_line_item_id: line_items.select(:id)), keep: true) # JOB-09: no longer live
      record!(:voided, by:, reason: void_reason)
      rework_drafts! # PAY-08: drafts work out their shares and credits again
      close_checkout_later # PAY-04
    end
  end

  # What the client was sent, for the revision record.
  def snapshot
    {
      "title" => title, "po_reference" => po_reference, "issued_on" => issued_on.iso8601, "due_on" => due_on.iso8601, "payment_terms" => payment_terms,
      "message" => message, "terms" => terms, "currency" => currency, "tax_rates" => tax_rates, "prices_include_tax" => prices_include_tax,
      "discount" => discount_value&.to_s, "discount_kind" => discount_kind, "subtotal_cents" => subtotal_cents, "tax_cents" => tax_cents,
      "total_cents" => total_cents, "quote_discount_share_cents" => quote_discount_share_cents, "quote_discount_parts" => quote_discount_parts, "tax_prior" => tax_prior, "credits" => credits.map(&:snapshot),
      "lines" => current_line_items.map { _1.attributes.slice(*%w[name description quantity unit unit_price_cents taxable discount_kind]).merge("discount" => _1.discount_value&.to_s, **_1.links) },
      "files" => attachments_attachments.includes(:blob).map { { "blob_id" => _1.blob_id, "filename" => _1.filename.to_s } }
    }
  end

  # PAY-01: completion photos from its jobs' visits (JOB-04, PAY-06: every job it bills), by
  # attachment id. Only those jobs' own photos, and each once; the invoice shares the stored file.
  def job_photos
    job_ids = invoice_jobs.map(&:job_id) | Array(job_id)
    return ActiveStorage::Attachment.none if job_ids.empty?

    ActiveStorage::Attachment.where(record_type: "Visit", name: "photos", record_id: Visit.where(job_id: job_ids).select(:id)).includes(:blob).order(:created_at)
  end

  def attach_job_photos(ids)
    attached = attachments_attachments.map(&:blob_id)
    job_photos.where(id: Array(ids).compact_blank).each do |photo|
      next if attached.include?(photo.blob_id)

      attachments.attach(photo.blob)
      attached << photo.blob_id
    end
  end

  def outstanding? = OUTSTANDING.include?(status)
  # PAY-09: not while a refund on it is under review.
  def overdue?(today = business.today) = outstanding? && due_on < today && !refund_review?
  scope :overdue, ->(today) { where(status: OUTSTANDING, due_on: ...today, refund_review_cents: 0) }

  def amount_paid = Money.new(amount_paid_cents, currency)
  def balance = Money.new([ total_cents - covered_cents, 0 ].max, currency)

  # #644 (07-payments D5): the client's other invoices for the same quote or job that still owe
  # something (sent or partly paid; never void or a draft), oldest first, so a page or PDF that
  # credits one of them doesn't read as the last thing to pay.
  def other_open_invoices
    return [] unless quote_id || job_id

    related = Invoice.where(id: InvoiceJob.where(job_id: invoice_jobs.select(:job_id)).select(:invoice_id))
    related = related.or(Invoice.where(quote_id:)) if quote_id
    related.where(client_id:, currency:, status: OUTSTANDING).where.not(id:).order(:sent_at, :id).to_a.select { _1.balance.positive? }
  end

  # #644: what the client still owes on this invoice and those others, or nil when there are no
  # others. `own`: this invoice's balance (a receipt passes it as of its payment).
  StillOwed = Data.define(:others, :total)

  def still_owed(own = balance)
    others = other_open_invoices
    StillOwed.new(others:, total: others.sum(own, &:balance)) if others.any?
  end

  # What counts against the total: what's been paid. PAY-07: for a deposit, also what was refunded
  # after it came off work invoices (take-backs bring that back, so it's never asked again here)
  # and what it no longer asks for (DepositInvoice#deposit_settlement). Other invoices have none of
  # these. PAY-09: refunds that were owed back, and those under review (InvoiceRefunds). `paid`: as of
  # a given payment.
  def covered_cents(paid = amount_paid_cents)
    paid.to_i + deposit_refunded_applied_cents.to_i + deposit_released_cents.to_i + refund_credit_cents.to_i + refund_review_cents.to_i
  end

  # The same in SQL, for lists and totals: what an invoice still owes.
  OWED_SQL = "GREATEST(invoices.total_cents - invoices.amount_paid_cents - invoices.deposit_refunded_applied_cents - invoices.deposit_released_cents " \
             "- invoices.refund_credit_cents - invoices.refund_review_cents, 0)".freeze

  # The due date a choice of terms gives, from the issue date ("custom" keeps the one chosen).
  def due_on_for(terms, issued = issued_on)
    days = Invoice.term_days(terms)
    days && issued ? issued + days : due_on
  end

  # A draft that was never sent can be deleted; anything sent is voided instead (part 2).
  def deletable? = draft? && sent_at.nil?

  # PAY-05: payments. One can be recorded on a sent invoice with a balance, or on a draft (paid
  # on the spot: recording marks it sent too), but not on a revision being prepared.
  def payable? = (status.in?(OUTSTANDING) || (draft? && !revising?)) && total_cents.positive? && line_items.any?

  # Records a cash, check, transfer or other payment. Returns the Payment; if it isn't valid
  # (or is more than the balance) nothing changes and the errors are on it.
  def record_payment!(by:, **attributes)
    transaction do
      lock_with_quote!
      payment = payments.new(business:, currency:, source: "recorded", recorded_by: by)
      payment.assign_attributes(attributes)
      raise ArgumentError, "Invoice #{number} can't take a payment now." unless payable?
      return payment unless payment_fits?(payment, available: balance.cents)

      if draft?
        refuse_unapproved_work! # #642
        issued, due = dates_when_sent
        update!(status: "sent", sent_at: Time.current, sent_by: by, issued_on: issued, due_on: due)
        UsageEvent.record!("invoice_sent", self, client:, at: sent_at) # #615: counts (InvoicePaymentsController checks the limit first)
        record!(:sent, by:, channel: "payment", revision:)
        ClientEvent.record!(client, :invoice_sent, subject: self, by:, channel: "payment", revision:) # CLI-05
        Funnel.reached!(business, :invoice_sent, client:) # #614
        QuoteWork.refresh!(quote_id, by:) if quote_id # QTE-09
        rework_drafts! # PAY-08, PAY-07: as mark_sent! does, the quote's other drafts credit what it now charges
      end
      payment.save!
      close_checkout_later # PAY-04: the balance changed under an open Checkout page
      record!(:payment_recorded, by:, payment: payment.uid, **payment.summary)
      ClientEvent.record!(client, :payment_recorded, subject: payment, by:, **payment.summary) # CLI-05
      Funnel.reached!(business, :payment_recorded, client:) # #614
      apply_payments!(by:)
      payment
    end
  end

  # PAY-04: whether the client can pay online now, from the invoice's link: something left to
  # pay on a sent invoice (not one being revised, a void one or an erased client's), at least
  # Stripe's smallest charge, and a business whose Stripe account takes charges.
  ONLINE_MINIMUM_CENTS = 50
  def online_payable? = outstanding? && balance.cents >= ONLINE_MINIMUM_CENTS && !client.erased? && business.active? && business.accepts_online_payments?

  # PAY-04: a payment Stripe confirmed (checkout.session.completed or payment_intent.succeeded).
  # Recorded once per PaymentIntent, whichever notification comes first; the money has been
  # taken, so it's recorded even if the invoice changed meanwhile: a revision being prepared is
  # dropped (the client paid what they were sent), and a void invoice keeps its status. A
  # dispute Stripe already knows about comes with it, so an earlier notification isn't lost. Returns [payment, new?, overpaid_cents].
  def record_online_payment!(intent_id:, amount_cents:, currency:, received_on: business.today, checkout_id: nil, method_detail: nil,
                             platform_fee_cents: 0, dispute: nil)
    transaction do
      lock_with_quote!
      existing = Payment.find_by(provider_payment_id: intent_id)
      next [ existing, false, 0 ] if existing

      discard_revision!(by: nil) if revising?
      # This payment's Checkout page is done; another one still open is for an old balance.
      checkout_session_id == checkout_id ? clear_checkout : close_checkout_later
      owed = void? ? 0 : balance.cents
      payment = payments.create!(business:, source: "online", payment_method: "card", amount_cents:, currency: currency.upcase,
                                 received_on:, reference: intent_id, provider_payment_id: intent_id,
                                 provider_checkout_id: checkout_id, method_detail:, platform_fee_cents:,
                                 dispute_status: dispute&.fetch("status"), disputed_cents: dispute ? dispute["amount_cents"].to_i.clamp(0, amount_cents) : 0)
      record!(:payment_received, payment: payment.uid, **payment.summary)
      ClientEvent.record!(client, :payment_recorded, subject: payment, by: nil, via: "client", **payment.summary) # CLI-05, NTF-04 payment_received
      Funnel.reached!(business, :payment_recorded, client:) # #614
      apply_payments!
      [ payment, true, [ amount_cents - owed, 0 ].max ]
    end
  end

  # PAY-04: the Checkout page open for this invoice, if it can still be paid for a while.
  def open_checkout?(within: 5.minutes) = checkout_session_id.present? && checkout_expires_at.present? && checkout_expires_at > within.from_now

  def remember_checkout!(session, amount_cents:, expires_at:)
    update_columns(checkout_session_id: session.fetch("id"), checkout_session_url: session.fetch("url"), checkout_amount_cents: amount_cents,
                   checkout_expires_at: expires_at)
  end

  def clear_checkout = update_columns(checkout_session_id: nil, checkout_session_url: nil, checkout_amount_cents: nil, checkout_expires_at: nil)

  # Closes the open Checkout page once this change commits (a payment recorded, voided, revised),
  # so it can't be paid for an amount that's no longer right.
  def close_checkout_later
    return unless (session_id = checkout_session_id)

    clear_checkout
    ActiveRecord.after_all_transactions_commit { ExpireCheckoutSessionJob.perform_later(id, session_id) }
  end

  # PAY-04: a dispute on an online payment, as Stripe reports it (a repeat changes nothing). The
  # invoice follows: a lost one can take it back to Partly paid or Sent. Returns the payment and
  # whether that reopened the invoice (OnlinePayments warns). Refunds: InvoiceRefunds.
  def reflect_dispute!(payment, status:, amount_cents:)
    adjust_online_payment(payment, :payment_disputed) { payment.assign_attributes(dispute_status: status, disputed_cents: amount_cents.clamp(0, payment.amount_cents)) }
  end

  # Corrects a recorded payment, with a reason; the history keeps what it was.
  def change_payment!(payment, by:, reason:, **attributes)
    adjust_payment(payment, by:, reason:) do
      before = payment.summary
      payment.assign_attributes(attributes)
      next payment unless payment_fits?(payment, available: change_room_cents(payment))

      payment.save!
      record!(:payment_changed, by:, payment: payment.uid, reason: reason.to_s.squish.first(200), before:, after: payment.summary)
      ClientEvent.record!(client, :payment_changed, subject: payment, by:, before:, after: payment.summary) # CLI-05
      payment
    end
  end

  # #582: the client's page lists the removal; a client who was emailed a receipt for it is emailed
  # that it was removed (owner, 2026-12-02: not for every fix, only once they were told it was paid).
  def delete_payment!(payment, by:, reason:)
    receipt_sent = payment.receipt_sent?
    adjust_payment(payment, by:, reason:) do
      raise ArgumentError, "This payment has a refund on it, so it stays on record." if payment.refunds.exists? || payment.refunded_cents.positive? # PAY-09

      payment.destroy!
      record!(:payment_deleted, by:, payment: payment.uid, reason: reason.to_s.squish.first(200), **payment.summary)
      ClientEvent.record!(client, :payment_deleted, subject: self, by:, **payment.summary) # CLI-05
      email_payment_removed(payment, by:) if receipt_sent
      payment
    end
  end

  # #582: "A $500.00 cash payment for INV-0001 was removed. $2,756.00 is left to pay."
  def payment_removed_text(summary, left: true)
    amount = Money.new(summary["amount_cents"].to_i, summary["currency"] || currency)
    method = Payment.method_in_sentence(summary["method"])
    still = left && balance.positive? ? " #{balance.format} is left to pay." : ""
    "A #{amount.format}#{" #{method}" if method} payment for #{number} was removed.#{still}"
  end

  # #582: payments removed after the client could see them, for the client page.
  def removed_payments = events.select { _1.kind == "payment_deleted" }

  # The amount paid, status and paid time from the payments: Paid once they cover the total
  # (paid_at: then), Partly paid, or back to Sent. Active client links follow (PLT-12): a year
  # after payment once it's paid, no end while it isn't.
  def apply_payments!(by: nil, nothing_due: false)
    # PAY-04: refunds and lost disputes don't count as paid. A void invoice stays void; only
    # its amount paid follows (money taken online after it was voided).
    paid_cents = payments.unscope(:order).counted_sum.to_i
    return update_columns(amount_paid_cents: paid_cents, amount_refunded_cents: payments.unscope(:order).sum(:refunded_cents), refund_review_cents: 0, updated_at: Time.current) if void?

    settle_deposit!(paid_cents) if deposit? # PAY-07: what's refunded after applying, before the status
    settle_refunds!(paid_cents) # PAY-09
    covered = covered_cents(paid_cents)
    status = if covered >= total_cents then "paid" elsif covered > refund_credit_cents + refund_review_cents then "partially_paid" else "sent" end
    changed = status != self.status
    assign_attributes(amount_paid_cents: paid_cents, status:, paid_at: (status == "paid" ? (paid_at || Time.current) : nil))
    save!(validate: false)
    # PAY-08: an invoice with nothing due is marked paid when it's sent; nobody paid it. PAY-09: nor
    # one whose money all went back because it was owed.
    nothing_due ||= status == "paid" && paid_cents.zero? && refund_credit_cents.positive?
    record!({ "paid" => :paid, "partially_paid" => :partially_paid, "sent" => :reopened }.fetch(status), by: (by unless nothing_due), **(nothing_due ? { nothing_due: true } : {})) if changed
    # CLI-05: paid in full, and no longer (a payment changed or deleted).
    ClientEvent.record!(client, :invoice_paid, subject: self, by:) if changed && status == "paid" && paid_cents.positive?
    ClientEvent.record!(client, :invoice_unpaid, subject: self, by:) if changed && status_previously_was == "paid"
    ClientLink.active.where(linkable: self).update_all(expires_at: client_link_expires_at)
    rework_drafts! if deposit? # PAY-07: the quote's work drafts apply what's paid of it now
  end

  def record!(kind, by: nil, **data) = InvoiceEvent.record!(self, kind, by:, **data)

  # PAY-06: every change of an invoice takes its quote's lock first (JOB-09's order: the quote,
  # then its lines), then the invoice's row, as billing does, so they can't deadlock. PAY-08: an
  # invoice for a job without a quote takes the job's lock first, as its billing does.
  def lock_with_quote!
    if quote_id then QuoteWork.lock!(quote_id)
    elsif job_id then WorkBilling.lock!(jobs: [ job_id ])
    end
    lock!
  end

  # The list's tabs. Overdue and awaiting payment depend on the business's today.
  FILTERS = { "all" => "All", "outstanding" => "Awaiting payment", "overdue" => "Overdue", "draft" => "Drafts", "paid" => "Paid",
              "void" => "Void" }.freeze
  def self.filtered(filter, today:)
    case filter
    when "all" then all
    when "outstanding" then where(status: OUTSTANDING)
    when "overdue" then overdue(today)
    else where(status: filter)
    end
  end

  # How many invoices each tab holds, in one query.
  def self.filter_counts(today:)
    counts = group(:status).group(Arel.sql(sanitize_sql_array([ "invoices.due_on < ? AND invoices.refund_review_cents = 0", today ]))).count
    by_status = counts.each_with_object(Hash.new(0)) { |((status, _), count), sums| sums[status] += count }
    overdue = counts.sum { |(status, late), count| OUTSTANDING.include?(status) && late ? count : 0 }
    { "all" => by_status.values.sum, "outstanding" => OUTSTANDING.sum { by_status[_1] }, "overdue" => overdue,
      "draft" => by_status["draft"], "paid" => by_status["paid"], "void" => by_status["void"] }
  end

  # What's owed on the outstanding invoices in a scope, per currency, and how much of it is overdue.
  def self.owed(today:)
    outstanding = where(status: OUTSTANDING)
    sum_by = ->(scope) { scope.group(:currency).sum(Arel.sql(OWED_SQL)).map { |currency, cents| Money.new(cents.to_i, currency) } }
    { outstanding: sum_by.(outstanding), overdue: sum_by.(outstanding.merge(overdue(today))) }
  end

  # PAY-02: what the client sees. A draft never (QTE-03's rule); a sent invoice being revised
  # shows "being updated" on its page, without the unfinished edits.
  def client_visible? = !draft?
  def client_page_visible? = client_visible? || revising?
  def client_link_partial = "client/invoices/invoice"

  # The link the client opens: one that doesn't expire while the invoice is unpaid, so a client
  # can always find what they owe; it's given an end a year after payment (PAY-04/PAY-05).
  CLIENT_LINK_AFTER_PAID = 1.year
  def client_link!
    ClientLink.active.where(linkable: self).order(created_at: :desc).first || ClientLink.issue!(self)
  end

  def client_link_expires_at
    case status
    when "paid" then (paid_at || updated_at) + CLIENT_LINK_AFTER_PAID
    when "void" then (voided_at || updated_at) + CLIENT_LINK_AFTER_PAID
    end
  end

  # PAY-02: the PDF (QTE-02's approach): sent invoices keep theirs until something on it
  # changes, including a payment (its balance); drafts are rendered fresh.
  def pdf_html = PdfDocument.render("pdfs/invoice", invoice: self, business:, details: details(live: !store_pdf?)) # #581: as sent
  def pdf_filename = "Invoice #{number}.pdf"
  def pdf_paper = PdfRenderer.paper_for(business.country)
  def store_pdf? = !draft?
  # 2: terms in words, for clients too (owner, 2026-11-22), so sent invoices' stored PDFs redo.
  # 3: a long property address wraps instead of running into the next column (#412).
  # 4: emoji and non-Latin scripts drawn instead of boxes (#489).
  PDF_VERSION = 4
  def pdf_fingerprint
    # #492: how to pay, as it is now (only when there is some, so other stored files stay as they are).
    how_to_pay = (Zlib.crc32(business.payment_instructions) if business.payment_instructions && outstanding? && balance.positive?)
    # PAY-07: a deposit's balance moves with what's applied, taken back and no longer asked (only
    # when there's some, so other stored files stay as they are).
    deposit = ([ deposit_refunded_applied_cents, deposit_released_cents ] if deposit? && covered_cents != amount_paid_cents)
    refunded = [ amount_refunded_cents, refund_credit_cents, refund_review_cents, due_on ] if refunds? # PAY-09
    [ PDF_VERSION, id, lock_version, status, amount_paid_cents, *pdf_details_fingerprint, *how_to_pay, *progress_fingerprint, *deposit, *owed_fingerprint, *refunded ].join(":")
  end

  # #644: what's still due on the invoices it credits, and its other open invoices, move as they're
  # paid (only when there are some, so other stored files stay as they are).
  def owed_fingerprint
    return [] if void?

    credited = client_credits.map(&:first).select { _1.outstanding? && _1.balance.positive? }.map { [ _1.id, _1.balance.cents ] }
    others = still_owed&.others.to_a.map { [ _1.id, _1.balance.cents ] }
    credited.any? || others.any? ? [ "owed", *credited, "others", *others ].flatten : []
  end

  # QTE-09: a progress invoice's "Where the work stands" moves as the quote's work and billing do, so
  # its figures are part of what a stored PDF must match.
  def progress_fingerprint
    summary = progress_summary or return []
    figures = summary.values_at(:quoted, :changes, :over_billed, :owed, :extra, :total, :before, :this, :after, :billed, :left, :percent).map { _1.respond_to?(:cents) ? _1.cents : _1 }
    # PAY-07: only when shown, so other invoices' stored PDFs still match.
    figures + ([ summary[:deposit_left].cents ] if summary[:deposit_left].positive?).to_a + ([ "spare", summary[:deposit_spare].cents ] if summary[:deposit_spare].positive?).to_a
  end

  def pdf_footer
    %(<div style="width:100%;margin:0 0.55in;display:flex;justify-content:space-between;font:7.5pt sans-serif;color:#64748b">) +
      %(<span>#{ERB::Util.h(details(live: !store_pdf?).business.name)}, invoice #{ERB::Util.h(number)}</span>) +
      %(<span>Page <span class="pageNumber"></span> of <span class="totalPages"></span></span></div>)
  end

  # #653: what the client sees has a due date while something is still owed on it; paid in full
  # (paid on the spot, often) or void, there's nothing to be due.
  def shows_due_date? = due_on.present? && !paid? && !void?

  # The status in words, for the client: from the status and balance alone, so a stored PDF
  # doesn't change when the due date passes (the page shows overdue separately).
  def client_state_label
    case status
    when "paid" then "Paid"
    when "void" then "Void"
    when "partially_paid" then "Partly paid"
    else "Unpaid"
    end
  end

  # By invoice number, or by client (name, phone, email or address, as CLI-02 searches).
  def self.search(query)
    query = query.to_s.strip
    return all if query.empty?

    where("invoices.number ILIKE ?", "%#{sanitize_sql_like(query)}%").or(where(client_id: Client.search(query).select(:id)))
  end

  # #645: a deposit is due on receipt, whatever the business's usual terms (the column's default is
  # the same value, so it's marked chosen).
  def due_on_receipt!
    self.payment_terms = "due_on_receipt"
    payment_terms_will_change!
    self
  end

  private

  # A payment can't be more than what's owed on the invoice.
  # The most a recorded payment can be changed to: the balance plus what it was. PAY-07: a deposit
  # whose money came off work invoices shows no balance, so a refund recorded by mistake could
  # never be put back; it can be up to the deposit's amount less its other payments.
  def change_room_cents(payment)
    room = balance.cents + payment.amount_cents_was.to_i
    return room unless deposit?

    others = payments.unscope(:order).where.not(id: payment.id).counted_sum.to_i
    [ room, total_cents - others ].max
  end

  def payment_fits?(payment, available:)
    return false unless payment.valid?

    if payment.amount_cents > available
      payment.errors.add(:amount, "is more than the #{payments? ? "balance" : "amount due"} (#{Money.new(available, currency).format})")
      return false
    end
    true
  end

  # Changing or deleting a payment: only recorded ones, only on a sent invoice, with a reason.
  def email_payment_removed(payment, by:)
    to = client.invoice_email&.value
    return if to.blank? || client.erased? || (by && !by.can_send_to_clients?)

    PaymentMailer.send_later(:removed, business:, to:, kind: "payment_removed", related: self, invoice_id: id, payment: payment.summary)
  end

  def adjust_payment(payment, by:, reason:)
    raise ArgumentError, "Say why." if reason.to_s.squish.empty?

    transaction do
      lock_with_quote!
      payment.lock!
      raise ArgumentError, "Online payments can't be changed here." if payment.online?
      raise ArgumentError, "Invoice #{number} is void." if void?

      result = yield
      apply_payments!(by:) if result.errors.empty?
      result
    end
  end

  def adjust_online_payment(payment, kind)
    transaction do
      lock_with_quote!
      payment.lock!
      yield
      next [ payment, false ] unless payment.changed?

      counted_before = payment.counted_cents_was
      payment.save!
      record!(kind, payment: payment.uid, refunded_cents: payment.refunded_cents, dispute: payment.dispute_status, **payment.summary)
      apply_payments!
      [ payment, outstanding? && payment.counted_cents < counted_before ]
    end
  end

  # Puts back what a revision recorded (Invoice#snapshot), for discard_revision!.
  def restore_snapshot(data)
    assign_attributes(data.slice(*%w[title po_reference issued_on due_on payment_terms message terms tax_rates prices_include_tax]))
    set_discount(data["discount_kind"], data["discount"])
    # PAY-06: a line keeps its key (so it's the same row, with its claim) and what it bills.
    lines = data["lines"].map { _1.slice(*%w[name description quantity unit taxable discount_kind]).merge("key" => _1["key"] || SecureRandom.uuid, "discount_value" => _1["discount"]) }
    sync_line_items(lines).zip(data["lines"]) do |item, line|
      item.unit_price_cents = line["unit_price_cents"]
      item.assign_attributes(line.slice(*%w[job_line_item_id quote_line_item_id final tax_rates discount_share_cents])) if line.key?("final")
    end
    # PAY-08: the shares and credits it was sent with (a sent invoice's aren't worked out again).
    self.quote_discount_share_cents = data["quote_discount_share_cents"].to_i
    self.quote_discount_parts = data["quote_discount_parts"].to_a
    self.tax_prior = data["tax_prior"].to_a
    credits.each(&:mark_for_destruction)
    data["credits"].to_a.each { credits.build(**_1.symbolize_keys, business:) }
    kept = data["files"].pluck("blob_id")
    attachments_attachments.each do |file|
      next if kept.include?(file.blob_id)

      # A file another revision recorded, or that's shared (a visit photo), only loses this link.
      recorded = revisions.any? { |revision| revision.snapshot["files"].to_a.any? { _1["blob_id"] == file.blob_id } }
      shared = ActiveStorage::Attachment.where(blob_id: file.blob_id).where.not(id: file.id).exists?
      recorded || shared ? file.delete : file.purge_later
    end
    present = attachments_attachments.map(&:blob_id)
    ActiveStorage::Blob.where(id: kept - present).each { attachments.attach(_1) }
  end

  def assign_number_and_defaults
    return unless business

    self.number ||= business.next_document_number(:invoice)
    self.currency ||= business.currency_code
    self.issued_on ||= business.today
    self.terms ||= business.invoice_terms
    self.tax_rate_list = TaxRate.for_new_document(client:, location:) if tax_rates.blank? && job.nil? && quote.nil?
    return if payment_terms_changed? # chosen

    days = business.invoice_due_days.to_i
    self.payment_terms = Invoice.terms_for(days)
    self.due_on ||= issued_on + days
  end

  # Terms other than "custom" set the due date from the issue date.
  # Fixed terms give the due date from the issue date. A custom date keeps its distance from the
  # issue date when only the issue date moves.
  def apply_payment_terms
    if Invoice.term_days(payment_terms) && issued_on
      self.due_on = due_on_for(payment_terms)
    elsif issued_on_changed? && issued_on_was && issued_on && due_on && !due_on_changed?
      self.due_on = due_on + (issued_on - issued_on_was)
    end
  end

  def belongs_with_client
    return unless client

    errors.add(:property, "must be one of this client's properties") if property && property.client_id != client_id
    errors.add(:job, "must be for the same client") if (Array(job) + invoice_jobs.filter_map(&:job)).any? { _1.client_id != client_id }
    errors.add(:quote, "must be for the same client") if quote && quote.client_id != client_id
  end

  def location_source = job || quote

  # #622: invoicing finishes work, so it carries on at an inactive location.
  def continues_work_at_location? = true

  def changes_quote_work? = quote_id && persisted? && association(:line_items).loaded? && line_items.any?(&:changed_for_autosave?)

  def keeps_invoiced_work
    removed = line_items.select { _1.marked_for_destruction? && _1.final && (_1.job_line_item_id || _1.quote_line_item_id) }
    errors.add(:base, "#{removed.map(&:name).to_sentence} #{removed.one? ? "is" : "are"} invoiced work. Void the invoice to take #{removed.one? ? "it" : "them"} off.") if removed.any?
  end

  # "Tree removal: only 7 are free to bill; the rest are on J-0002."
  def direct_lines_within_claims
    line_items.each do |item|
      claim = item.direct_claim
      next unless claim && !item.marked_for_destruction? && item.quantity.to_d > claim.quantity.to_d

      line = QuoteLineItem.find(item.quote_line_item_id)
      free = claim.quantity.to_d + line.to_do_quantity
      next if item.quantity.to_d <= free

      holders = line.claims.live.where.not(id: claim.id).includes(:job, invoice_line_item: :invoice).order(:id)
                    .map { _1.job&.number || _1.invoice_line_item&.invoice&.number }.compact.uniq
      errors.add(:base, "#{item.name}: only #{QuoteWork.number(free)} #{free == 1 ? "is" : "are"} free to bill" \
                        "#{"; the rest #{holders.one? ? "is" : "are"} on #{holders.to_sentence}" if holders.any?}.")
    end
  end
end
