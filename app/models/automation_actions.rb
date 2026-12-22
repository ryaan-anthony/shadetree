# NTF-04: what an automation can do. Each action logs its result on the run ("done",
# "skipped" with why, or "failed" with the error), so one failing action doesn't hide the others.
module AutomationActions
  module_function

  # Each action in its own savepoint: a database error in one rolls back only that one, and the
  # run (and its log) carries on.
  def perform(action, run)
    type = action["type"]
    return run.note!(type.to_s, "failed", "Unknown action.") unless AutomationRule::ACTIONS.key?(type)

    result, detail = ActiveRecord::Base.transaction(requires_new: true) { public_send(type, action, run.subject, run) }
    run.note!(type, result, detail)
  rescue StandardError => e
    Rails.error.report(e, context: { automation_run_id: run.id, action: type })
    run.note!(type, "failed", e.message.truncate(200))
  end

  # The quote or invoice a record is about (a payment's invoice), for the once-per-document
  # rule, totals and the client's button.
  def document_for(subject)
    case subject
    when Payment then subject.invoice
    else subject
    end
  end

  # Client erasure (INS-02) leaves documents in place; automations never act for an erased client.
  def client_erased?(subject)
    client = client_for(subject)
    client.respond_to?(:erased?) && client.erased?
  end

  # A short name for the record in logs and notice titles: its number, never the client's name (so
  # the run's log needs no scrubbing when a client is erased; the notice's body has the name).
  def label_for(subject)
    subject.try(:number) || subject.try(:job)&.number || subject.model_name.human.downcase
  end

  def client_for(subject)
    case subject
    when Visit then subject.job.client
    when Payment then subject.invoice.client
    else subject.client
    end
  end

  # Client emails go out only once the business's owner has confirmed their email (as for
  # request confirmations); otherwise the step is skipped and says why.
  def sender_blocked?(run) = !run.business.owner&.can_send_to_clients?
  SENDER_BLOCKED = "Emails to clients wait until the owner confirms their email address.".freeze
  NEEDS_CONTACT = "Quotes and invoices wait until the business has a phone or email in Settings.".freeze

  def send_template(action, subject, run)
    return [ "skipped", SENDER_BLOCKED ] if sender_blocked?(run)
    template = MessageTemplate.custom.find_by(uid: action["template"]) or return [ "skipped", "The template was deleted." ]
    client = client_for(subject)
    email = (document_for(subject).is_a?(Invoice) ? client&.invoice_email : client&.primary_email)&.value or return [ "skipped", "The client has no email address." ]
    document = document_for(subject)
    delivery = AutomationDelivery.create_or_find_by!(message_template: template, subject: document, round: Automation.round_of(document))
    return [ "skipped", "The client already got “#{template.name}” about #{label_for(document)}." ] unless delivery.previously_new_record?

    AutomationMailer.send_later(:template_email, business: run.business, to: email, kind: "automated_message", related: document,
                                          template_id: template.id, subject_type: subject.class.name, subject_id: subject.id)
    [ "done", "Emailed “#{template.name}” to the client." ]
  end

  def notify_team(action, subject, run)
    permission = action["team"] == "schedule" ? :schedule : :office
    users = run.business.business_users.active.includes(:user).select { _1.can?(permission) }.map(&:user)
    return [ "skipped", "Nobody to notify." ] if users.empty?

    document = document_for(subject)
    NotificationType.deliver("automation", business: run.business, to: users, title: "#{run.rule_name}: #{label_for(subject)}",
                             body: notice_body(subject), subject: document, path: notice_path(subject))
    [ "done", "Notified #{users.size} #{"person".pluralize(users.size)}." ]
  end

  def create_job(_action, quote, _run)
    return [ "skipped", "The quote isn't approved." ] unless quote.status == "approved"
    # JOB-09: it takes everything still to do, or is skipped saying why.
    job = Job.from_quote!(quote)
    [ "done", "Created #{job.number}." ]
  rescue Job::NotOpen, QuoteWork::Refused => e
    [ "skipped", e.message ]
  end

  def invoice_job(action, job, run)
    return [ "skipped", "The job isn't completed." ] unless job.status == "completed"
    # PAY-06: what's left to bill (WorkBilling re-reads it under the lock, so a click at the same
    # moment can't bill it twice).
    return [ "skipped", "Nothing on the job is left to bill." ] if WorkBilling.unbilled_lines(job).empty?
    return [ "skipped", "A line added on site needs a price first." ] if job.line_items.any?(&:price_pending) # JOB-09

    invoice = Invoice.from_job!(job)
    return [ "done", "Created #{invoice.number} as a draft for you to check." ] if action["mode"] == "draft" # #509
    email = job.client.invoice_email&.value # #656
    return [ "done", "Created #{invoice.number} as a draft: the client has no email address." ] unless email && invoice.sendable?
    return [ "done", "Created #{invoice.number} as a draft. #{SENDER_BLOCKED}" ] if sender_blocked?(run)
    # #519: a client must be able to reach the business before anything is sent.
    return needs_contact(invoice, run) unless invoice.contact_reachable?
    # #289: nothing to pay (or a credit) waits for someone to look, as the send page asks.
    return [ "done", "Created #{invoice.number} as a draft: it comes to #{invoice.totals.total.format}." ] unless invoice.sendable_total?

    Invoice.transaction do
      invoice_send = invoice.mark_sent!(by: nil, channel: "email", recipient: email)
      link = invoice.client_link!
      message = InvoiceMailer.send_later(:sent, business: run.business, to: email, kind: "invoice_sent", related: invoice, invoice_id: invoice.id,
                                                revision: invoice.revision, link_id: link.id, subject: InvoiceMailer.default_subject(invoice), message: nil)
      invoice_send.update!(email_message: message)
    end
    [ "done", "Created and emailed #{invoice.number}." ]
  rescue WorkBilling::Refused => e
    [ "skipped", e.message ]
  end

  # #519: kept as a draft, and the office is told, since nobody asked to send it by hand.
  def needs_contact(invoice, run)
    users = run.business.business_users.active.includes(:user).select { _1.can?(:office) }.map(&:user)
    NotificationType.deliver("automation", business: run.business, to: users, path: notice_path(invoice),
                             title: "#{invoice.number} is waiting as a draft: add your phone or email in Settings") if users.any?
    [ "done", "Created #{invoice.number} as a draft. #{NEEDS_CONTACT}" ]
  end

  def tag_client(action, subject, _run)
    client = client_for(subject) or return [ "skipped", "No client." ]
    tag = action["tag"].to_s.squish.downcase
    return [ "skipped", "Already tagged “#{tag}”." ] if client.tags.include?(tag)

    client.update!(tags: client.tags + [ tag ])
    [ "done", "Tagged the client “#{tag}”." ]
  end

  # #588 (E-MAIL-31): what the team needs without opening it: the client, the amount and, for a
  # declined quote, the client's reason. The notice is about the record (its subject), so erasing
  # the client scrubs the name from it (INS-02).
  def notice_body(subject)
    document = document_for(subject)
    amount = case document
    when Quote then document.totals.total
    when Invoice then document.balance
    end
    reason = document.responses.last&.message if document.is_a?(Quote) && document.status == "declined"
    [ client_for(subject)&.display_name, amount&.format, ("Reason: “#{reason.squish}”" if reason.present?) ].compact.join(" · ").presence
  end

  def notice_path(subject)
    helpers = Rails.application.routes.url_helpers
    case subject
    when Quote then helpers.admin_quote_path(subject)
    when Invoice then helpers.admin_invoice_path(subject)
    when Payment then helpers.admin_invoice_path(subject.invoice)
    when Job then helpers.admin_job_path(subject)
    when Visit then helpers.admin_job_path(subject.job)
    when ServiceRequest then helpers.admin_service_request_path(subject)
    end
  end
end
