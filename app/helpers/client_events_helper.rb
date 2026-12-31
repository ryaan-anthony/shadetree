# The words, icon and link for a line of the client timeline (CLI-05).
module ClientEventsHelper
  CHANNELS = { "email" => "by email", "link" => "as a link", "payment" => "(paid on the spot)" }.freeze

  # [icon, text, path]; the path is nil when there's nothing to open (or the subject is gone).
  def client_event_parts(event)
    subject = event.subject
    data = event.data
    case event.kind
    when "request_received"
      # #511: a form request that matched this client under another name says who typed it.
      note = if subject&.created_by_id then " (entered by staff)" elsif (typed = subject&.typed_name) then " (typed as “#{typed}”)" end
      [ "inbox", "#{subject&.title || "Request"} received#{note}", subject && admin_service_request_path(subject) ]
    when "quote_sent"
      what = data["copy"] ? "Copy of approved quote" : "Quote" # #289
      [ "send", "#{what} #{subject&.number} sent #{CHANNELS[data["channel"]]} #{revision_note(data) unless data["copy"]}".squish, subject && staff_quote_path(subject) ]
    when "quote_viewed", "invoice_viewed"
      kind = event.kind.delete_suffix("_viewed")
      [ "eye", "#{event.client.display_name} opened #{kind} #{subject&.number}", subject && (kind == "quote" ? staff_quote_path(subject) : staff_invoice_path(subject)) ]
    when "quote_approved", "quote_declined", "quote_changes_requested"
      [ RESPONSE_ICONS.fetch(event.kind), quote_response_text(event, subject), subject && staff_quote_path(subject) ]
    when "visit_scheduled" then [ "calendar", "Visit booked for #{data["when"]}#{visit_note(subject, data)}", subject && admin_job_path(subject.job) ]
    when "follow_up_booked" # CLI-07: a site visit for a request (calls aren't on the timeline)
      [ "map-pin", "Site visit booked for #{data["when"]}#{" (#{subject.title.downcase_first})" if subject}", subject && admin_service_request_path(subject) ]
    when "visit_on_the_way" # JOB-12: the sender's name is read from the account, never stored
      arrives = subject && subject.on_the_way_time_label(Time.iso8601(data["arrives_at"]))
      [ "truck", "#{event.user&.first_name.presence || event.actor_label} was on the way#{", arriving about #{arrives}" if arrives}", subject && admin_job_path(subject.job) ]
    when "visit_completed" then [ "check-square", "Visit done#{" for #{subject.job.number}" if subject}", subject && admin_job_path(subject.job) ]
    when "visit_reopened" then [ "rotate-ccw", "Visit reopened#{" for #{subject.job.number}" if subject}", subject && admin_job_path(subject.job) ]
    when "visit_cancelled" # #496: closed by completing the job reads as not needed
      by_job = data.fetch("by_job") { subject&.ended_by_job? }
      [ by_job ? "check-square" : "x-circle", "Visit on #{data["when"]} #{by_job ? "not needed: job completed" : "cancelled"}#{" (#{subject.job.number})" if subject}", subject && admin_job_path(subject.job) ]
    when "invoice_sent"
      [ "send", "#{subject&.kind_label || "Invoice"} #{subject&.number} sent #{CHANNELS[data["channel"]]} #{revision_note(data)}".squish, subject && staff_invoice_path(subject) ]
    when "invoice_paid" then [ "check-circle", "Invoice #{subject&.number} paid in full", subject && staff_invoice_path(subject) ]
    when "invoice_unpaid" then [ "rotate-ccw", "Invoice #{subject&.number} no longer paid in full", subject && staff_invoice_path(subject) ]
    when "payment_recorded"
      [ "dollar-sign", "Payment: #{payment_summary_text(data)}#{" on #{subject.invoice.number}" if subject}#{" (since deleted)" unless subject}", subject && admin_invoice_path(subject.invoice) ]
    when "payment_changed"
      [ "edit-3", "Payment changed: #{payment_change_text(data["before"], data["after"])}", subject && admin_invoice_path(subject.invoice) ]
    when "payment_deleted" then [ "trash", "Payment deleted: #{payment_summary_text(data)} on #{subject&.number}", subject && admin_invoice_path(subject) ]
    # PAY-09
    when "payment_refunded" then [ "rotate-ccw", "#{refund_amount(data)} refunded on #{subject&.number}", subject && admin_invoice_path(subject) ]
    when "refund_decided"
      [ "check-square", "Refund of #{refund_amount(data)} on #{subject&.number}: #{RefundDecision::KINDS.fetch(data["decision"]).downcase_first}", subject && admin_invoice_path(subject) ]
    when "refund_failed" then [ "alert-triangle", "Refund of #{refund_amount(data)} on #{subject&.number} didn't go through", subject && admin_invoice_path(subject) ]
    when "email_bounced"
      # Bounces and (QA #274) other emails that couldn't be sent, linked to what they were about.
      # The line also carries an "Email not delivered" badge (the timeline partial).
      related = subject&.related
      about, path = case related
      when Quote then [ "Quote #{related.number}", staff_quote_path(related) ]
      when Invoice then [ "#{related.kind_label} #{related.number}", staff_invoice_path(related) ]
      else [ ("“#{subject.subject}”" if subject&.subject), nil ]
      end
      [ "alert-triangle", subject ? "#{about || "An email"} to #{subject.to}: #{subject.problem_reason}" : "An email wasn't delivered", path ]
    when "email_complained"
      # NTF-05: a late report that the client marked an email as spam; the address is blocked.
      related = subject&.related
      about, path = case related
      when Quote then [ " (Quote #{related.number})", staff_quote_path(related) ]
      when Invoice then [ " (Invoice #{related.number})", staff_invoice_path(related) ]
      else [ "", nil ]
      end
      [ "slash", "Marked an email as spam#{about}", path ]
    when "note_added" then [ "message-square", subject&.body || "Note deleted", nil ]
    # NTF-08
    when "text_received", "text_sent"
      [ "message-square", "#{event.kind == "text_sent" ? "Texted them" : "They texted"}#{": “#{subject.body.truncate(160)}”" if subject}", subject && admin_conversation_path(event.client) ]
    # QTE-09: a quote's work, as jobs take it, drop it and finish it.
    when "job_created"
      occurrence = " (visit #{data["occurrence"]} of a repeating quote)" if data["occurrence"] # JOB-10
      [ "briefcase", "Job #{subject&.number} made from quote #{data["quote"]}#{occurrence}#{work_items_note(data)}".squish, subject && admin_job_path(subject) ]
    when "job_cancelled"
      how = { "rebook" => "back to do", "not_going_ahead" => "not going ahead" }[data["work"]]
      [ "x-circle", "Job #{subject&.number} cancelled#{"; #{how}: #{work_items_text(data)}" if how && data["items"].present?}#{note_text(data)}", subject && admin_job_path(subject) ]
    when "work_not_going_ahead"
      [ "slash", "Not going ahead on quote #{subject&.number}: #{work_items_text(data)}#{note_text(data)}", subject && staff_quote_path(subject) ]
    when "work_back_to_do"
      [ "rotate-ccw", "Back to do on quote #{subject&.number}: #{work_items_text(data)}", subject && staff_quote_path(subject) ]
    when "quote_closed"
      [ "check-circle", "Quote #{subject&.number} closed: all its work is done or not going ahead", subject && staff_quote_path(subject) ]
    # QTE-10: change orders.
    when "change_order_sent"
      [ "send", "Change order #{data["number"]} on quote #{subject&.number} sent #{CHANNELS[data["channel"]]} (#{data["total"]})".squish, subject && staff_quote_path(subject) ]
    when "change_order_approved", "change_order_declined"
      verb = event.kind == "change_order_approved" ? "approved" : "declined"
      [ verb == "approved" ? "check-circle" : "x-circle", "#{event.client.display_name} #{verb} change order #{data["number"]} on quote #{subject&.number}", subject && staff_quote_path(subject) ]
    when "quote_changed"
      [ "edit-3", "Quote #{subject&.number} changed (#{data["total"]}): #{Array(data["changes"]).join("; ")}", subject && staff_quote_path(subject) ]
    end
  end

  # Who did it: a client's own answer names them, staff's shows who recorded it.
  def client_event_actor(event)
    return event.client.display_name if event.data["via"] == "client"

    event.actor_label
  end

  RESPONSE_ICONS = { "quote_approved" => "check-circle", "quote_declined" => "x-circle", "quote_changes_requested" => "edit-3" }.freeze

  private

  def quote_response_text(event, quote)
    number = quote&.number
    if event.data["via"] == "client"
      { "quote_approved" => "#{event.client.display_name} approved quote #{number}", "quote_declined" => "#{event.client.display_name} declined quote #{number}",
        "quote_changes_requested" => "#{event.client.display_name} asked for changes to quote #{number}" }.fetch(event.kind)
    else
      { "quote_approved" => "Approval of quote #{number} recorded", "quote_declined" => "Quote #{number} marked declined",
        "quote_changes_requested" => "Changes to quote #{number} noted" }.fetch(event.kind)
    end
  end

  # A booked visit that has since moved or been cancelled says so.
  def visit_note(visit, data)
    return "" unless visit
    return " (#{visit.job.number}, #{visit.ended_by_job? ? "not needed: job completed" : "since cancelled"})" if visit.status == "cancelled" # #496

    now = visit.when_label(with_year: true)
    now == data["when"] ? " (#{visit.job.number})" : " (#{visit.job.number}, now #{now})"
  end

  # "Tree removal (4 of 10), Gutters"
  def work_items_text(data)
    Array(data["items"]).map { |item| item["of"] ? "#{item["name"]} (#{item["quantity"]} of #{item["of"]})" : item["name"] }.to_sentence
  end

  def work_items_note(data) = data["items"].present? ? ": #{work_items_text(data)}" : ""
  def note_text(data) = data["note"].present? ? " (“#{data["note"]}”)" : ""

  def revision_note(data) = data["revision"].to_i > 1 ? "(revision #{data["revision"]})" : ""

  def refund_amount(data) = money(Money.new(data["amount_cents"].to_i, data["currency"]))
end
