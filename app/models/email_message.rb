# One outbound client-facing email (NTF-01): who it went to, what it was about, and what
# became of it as the SMTP server reported it (ADR 0017).
class EmailMessage < ApplicationRecord
  include BusinessOwned

  # bounced: the mail server refused the address; suppressed: not sent, the address is blocked;
  # complained: the client marked it as spam (NTF-05), which blocks the address but isn't a
  # delivery problem to warn about or resend.
  # held (#580): waiting for Shadetree's quick check after the business was renamed; released, it's queued.
  STATUSES = %w[queued held sent bounced failed suppressed complained].freeze
  PROBLEMS = %w[bounced failed suppressed].freeze

  belongs_to :related, polymorphic: true, optional: true

  normalizes :to, with: ->(email) { email.to_s.strip.downcase }

  validates :kind, inclusion: { in: -> { EmailCatalog.kinds } }
  validates :to, presence: true
  validates :status, inclusion: { in: STATUSES }

  scope :recent, -> { order(created_at: :desc, id: :desc) }

  # #289: emails about one client's own records (their quotes, invoices, payments, jobs, visits
  # and requests), not every email to an address: two clients can share one (a couple, a test
  # address), and each should only see their own.
  scope :about_client, ->(client) {
    invoices = Invoice.where(client:).select(:id)
    where(related_type: "Quote", related_id: Quote.where(client:).select(:id))
      .or(where(related_type: "Invoice", related_id: invoices))
      .or(where(related_type: "Payment", related_id: Payment.where(invoice_id: invoices).select(:id)))
      .or(where(related_type: "Job", related_id: Job.where(client:).select(:id)))
      .or(where(related_type: "ServiceRequest", related_id: ServiceRequest.where(client:).select(:id)))
      .or(where(related_type: "Visit", related_id: Visit.where(job_id: Job.where(client:).select(:id)).select(:id))) # automations' emails
  }

  # Client email a business can trigger in an hour (the platform's sending domain isn't a
  # relay). Staff sends are rate limited at the controller; email a client's action triggers
  # (an approval confirmation to an address they typed) checks this before queueing.
  CLIENT_EMAILS_PER_HOUR = 30
  def self.hourly_limit_reached? = where(created_at: 1.hour.ago..).count >= CLIENT_EMAILS_PER_HOUR
  scope :problems, -> { where(status: PROBLEMS) }

  # Reported to operators when a client email fails on Shadetree's side (QA #274).
  class UndeliveredOnOurSide < StandardError; end

  def problem? = status.in?(PROBLEMS)

  # NTF-05: the CCs the quote or invoice send copied this email to, lowercased, in order. Pass the
  # send's cc when it's at hand (the send history), to skip looking the send up.
  def cc_addresses(cc = nil)
    cc ||= (QuoteSend.find_by(email_message_id: id) || InvoiceSend.find_by(email_message_id: id))&.cc
    cc.to_s.split(/[,;\s]+/).compact_blank.map(&:downcase)
  end

  # announce: the mail server refused it or it couldn't be sent (ClientMailDeliveryJob, or a late
  # report, NTF-05), so it's announced (see #announce_undelivered), once, when its status changes.
  # notify: false keeps it to the client's timeline (a late bounce once the client answered or
  # paid, or of an email that isn't the document). Emails skipped before sending (the document
  # changed, a blocked address) are only marked.
  def mark!(status, at: Time.current, announce: status == "bounced", notify: true, **attributes)
    stamp = { "sent" => :sent_at, "bounced" => :bounced_at, "failed" => :failed_at, "complained" => :complained_at }[status]
    Tenancy.with_business(business) do
      transaction do
        update!(status:, **(stamp ? { stamp => at } : {}), **attributes)
        announce_undelivered(at, notify:) if announce && problem? && saved_change_to_status?
      end
    end
  end

  # The failure is Shadetree's, not the client's address: our mail server rejected our
  # credentials, or there's no reply from a receiving server at all (a relay outage past the
  # retries, an unexpected error).
  def our_side? = status == "failed" && (error.to_s.include?("credentials rejected") || reply_code.nil?)

  # When it went wrong, for the "not delivered" warnings.
  def problem_at = bounced_at || failed_at || updated_at

  # The mail server's reply code ("554 5.7.1"), or a late report's lone status ("5.7.1", NTF-05),
  # kept for anyone checking with the provider. Only the code is stored, never the server's text
  # (ADR 0017).
  def reply_code = error.to_s[/\b[45]\d\d(?: \d\.\d{1,3}\.\d{1,3})?\b|\b[45]\.\d{1,3}\.\d{1,3}\b/]

  CC_PROBLEM_LABELS = { "mailbox" => "Address refused", "refused" => "Couldn't send", "complaint" => "Marked as spam" }.freeze

  # NTF-05: the CCs a late report was about, for the send history: [address, label, code].
  def cc_problem_summaries(cc)
    return [] if cc_problems.empty?

    addresses = cc_addresses(cc)
    cc_problems.filter_map do |problem|
      address = addresses[problem["position"].to_i] or next
      [ address, CC_PROBLEM_LABELS.fetch(problem["reason"], "Couldn't send"), problem["code"] ]
    end
  end

  # Whose email it was: the client of its quote, invoice, job or request (a receipt: its invoice's).
  def client = related.is_a?(Payment) ? related.invoice.client : related.try(:client)

  # Why it wasn't delivered, in plain words for staff (the error keeps the reply code).
  def problem_reason
    text = error.to_s
    case status
    when "suppressed" then "It wasn't sent: an earlier email to this address was refused, so the address is blocked."
    when "bounced"
      if text.include?("one of the addresses") then "The receiving mail server refused one of the addresses (the client's or a CC)."
      else "The receiving mail server says this address doesn't exist or can't take email."
      end
    else
      if our_side? && (text.include?("credentials rejected") || text.start_with?("The mail server", "Something went wrong"))
        "Something went wrong on Shadetree's side, not with the address. We've been told; try again later."
      elsif text.include?("refused the email") then "The receiving mail server rejected the email."
      elsif text.include?("couldn't take the email") then "The mail server didn't take it, even after trying again for about four hours."
      else text.presence || "It couldn't be sent."
      end
    end
  end

  # #580: a client email held while Shadetree checks a renamed business (ClientMailer.send_later):
  # what to send is kept, and releasing it sends it as it would have gone. #673: or held because
  # a new account used its day's emails (hold_reason "daily_limit", NewAccountLimits).
  scope :held, -> { where(status: "held") }
  scope :held_for_review, -> { held.where(hold_reason: nil) }
  scope :held_for_limit, -> { held.where(hold_reason: "daily_limit") }

  def daily_limit? = status == "held" && hold_reason == "daily_limit"

  # Releases a business's held emails, oldest first, within a new account's limit for today; the
  # rest wait for tomorrow (ReleaseHeldEmailsJob). Returns those released.
  def self.release_held!(business, scope)
    emails = scope.order(:created_at, :id).lock("FOR UPDATE SKIP LOCKED").to_a
    remaining = NewAccountLimits.remaining_today(business)
    now, later = remaining ? [ emails.first(remaining), emails.drop(remaining) ] : [ emails, [] ]
    later.each { _1.update!(hold_reason: "daily_limit") }
    now.each(&:release!)
  end

  def release!
    data = held_delivery.to_h
    mailer = data["mailer"].to_s.safe_constantize
    raise ArgumentError, "not a client email" unless mailer.is_a?(Class) && mailer <= ClientMailer && mailer.action_methods.include?(data["action"].to_s)

    params = ActiveJob::Arguments.deserialize(data["params"].to_a).first.to_h
    update!(status: "queued", held_delivery: nil, hold_reason: nil, released_at: Time.current)
    mailer.with(**params.symbolize_keys, business_id:, email_message_id: id).public_send(data["action"]).deliver_later
  end

  # Not sent: the business was suspended after review.
  def cancel_hold!(reason) = update!(status: "failed", held_delivery: nil, failed_at: Time.current, error: reason)

  # Plain words for staff.
  def status_label
    return "Goes out tomorrow" if daily_limit? # #673

    { "queued" => "Sending", "held" => "Held for a quick check", "sent" => "Sent", "bounced" => "Address refused", "failed" => "Couldn't send",
      "suppressed" => "Not sent: address blocked", "complained" => "Marked as spam" }.fetch(status)
  end

  private

  # CLI-05: an email that didn't arrive shows on the client's timeline; NTF-02: the team is told,
  # so someone fixes the address and resends. Not for a test email (staff's own address), nor
  # for an old send that a later one has replaced (the document's page has nothing to warn
  # about). A failure on Shadetree's side goes to operators, once, instead of every team.
  def announce_undelivered(at, notify: true)
    return if kind == "test_message" || superseded?

    ClientEvent.record!(client, :email_bounced, subject: self, at:) if client
    if !notify then nil
    elsif our_side?
      Rails.error.report(UndeliveredOnOurSide.new("client email failed on our side: #{error}"), handled: true,
                         context: { record_type: "EmailMessage", record_id: id, business_id:, kind: }) # "email" keys are filtered
    else
      NotificationType.deliver("email_not_delivered", business:, subject: notification_subject, title: "An email#{" to #{client.display_name}" if client} wasn't delivered",
                               body: "#{about}: #{problem_reason}", path: staff_path(client))
    end
  end

  # A send of a quote or invoice whose document has been sent by email again since.
  def superseded?
    sends = related.try(:sends) or return false
    emailed = sends.unscope(:order).where(channel: "email")
    emailed.exists?(email_message_id: id) && emailed.order(created_at: :desc, id: :desc).pick(:email_message_id) != id
  end

  # Receipts are about a payment; the notice is filed under its invoice (so erasing the client
  # scrubs it, INS-02).
  def notification_subject = related.is_a?(Payment) ? related.invoice : (related || self)

  # What the email was: the quote or invoice itself when that's what was sent, otherwise its
  # kind ("Automated message for Quote Q-0001", "Payment receipt for Invoice INV-0001").
  def about
    return document_label if kind.in?(%w[quote_sent invoice_sent]) && document_label

    [ EmailCatalog.find(kind).name, document_label ].compact.join(" for ")
  end

  def document_label
    case related
    when Quote then "Quote #{related.number}"
    when Invoice then "Invoice #{related.number}"
    when Payment then "Invoice #{related.invoice.number}"
    end
  end

  def staff_path(client)
    routes = Rails.application.routes.url_helpers
    case related
    when Quote then routes.admin_quote_path(related)
    when Invoice then routes.admin_invoice_path(related)
    when Payment then routes.admin_invoice_path(related.invoice)
    else client ? routes.admin_client_path(client) : routes.admin_root_path
    end
  end
end
