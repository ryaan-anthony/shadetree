module JobsHelper
  def job_status_badge(job) = status_badge(:job, job.status)
  # #496: a visit closed by completing its job reads "Not needed", not "Cancelled".
  def visit_status_badge(visit) = status_badge(:visit, visit.status, ("Not needed" if visit.ended_by_job?))

  # JOB-09: what a job holds of a quote line, on the quote's Progress card (QTE-11): "10 (scheduled)"; a job
  # completed short, what was done of it, with the line's unit (PLT-18): "2 of 10 visits done" (#473).
  def claim_quantity(claim, job, quote_line)
    held = claim.quantity.to_d
    done = claim.job_line_item
    return "#{QuoteWork.number(held)} (#{job.status_label.downcase})" unless job.status == "completed" && done && done.quantity.to_d < held

    "#{done.quantity_number} of #{QuoteLineItem.new(quantity: held, unit: quote_line.unit).quantity_label} done" # DocumentLine's units, as PLT-18 writes them
  end

  # CAT-07: " MST" after a time on My day when the work is in another zone than the business's
  # (My day names the business's zone once at the top).
  def other_zone_label(item)
    return if item.starts_at.nil? || item.time_zone.tzinfo == current_business.time_zone.tzinfo

    tag.span(" #{item.starts_at.in_time_zone(item.time_zone).strftime("%Z")}", class: "font-normal text-muted")
  end

  # Home's own day (#289, JOB-06): "2 visits", "1 visit and 1 request follow-up", "1 request
  # follow-up", or "Nothing today".
  def day_items_count(items)
    return "Nothing today" if items.empty?

    follow_ups = items.count { !_1.is_a?(Visit) }
    visits = items.size - follow_ups
    parts = [ (pluralize(visits, "visit") if visits.positive? || follow_ups.zero?), (pluralize(follow_ups, "request follow-up") if follow_ups.positive?) ]
    parts.compact.to_sentence
  end

  # JOB-12: whether an "On my way" send emailed the client, for the visit's history.
  ON_THE_WAY_EMAIL = { nil => "emailed", "small_change" => "not emailed: less than #{OnTheWay::UPDATE_EMAIL_MINUTES} minutes from the last email",
                       "no_email" => "not emailed: no usable email address", "email_limit" => "not emailed: the hourly email limit" }.freeze

  # JOB-12: "On the way · about 11:15 am" for staff on the schedule and job page, while the client's card shows.
  def on_the_way_label(visit) = ("On the way · about #{visit.on_the_way_time_label}" if visit.on_the_way?)

  # JOB-12: with no email for the client, a text from the technician's own phone, filled in:
  # "sms:5550100100?&body=Hi, it's Marcus from …". Without it, a plain sms: link.
  def visit_sms_href(visit, digits)
    return "sms:#{digits}" unless visit.on_the_way? && visit.on_the_way_email.nil?

    me = current_user.first_name.presence
    text = "Hi, it's #{me || current_business.name}#{" from #{current_business.name}" if me}. I'm on the way, arriving about #{visit.on_the_way_time_label}."
    "sms:#{digits}?&body=#{ERB::Util.url_encode(text)}"
  end

  # JOB-02: one line of a visit's history.
  def visit_event_text(event)
    data = event.data
    case event.kind
    when "scheduled" then "Scheduled"
    when "rescheduled" then "Moved from #{data.dig("from", "when") || data["from"]} to #{data.dig("to", "when") || data["to"]}"
    when "reassigned"
      [ ("Added #{data["added"].to_sentence}" if data["added"].present?), ("removed #{data["removed"].to_sentence}" if data["removed"].present?) ].compact.join(", ").upcase_first
    when "updated" then "Changed the #{data["changed"].map { { "duration_minutes" => "duration", "instructions" => "instructions" }.fetch(_1, _1) }.to_sentence}"
    when "cancelled"
      if data["reason"] == Visit::JOB_COMPLETED && data.fetch("by_job", true) then "Not needed: job completed" # #496
      elsif data["reason"] then "Cancelled: “#{data["reason"]}”"
      else "Cancelled"
      end
    when "on_the_way" then "On the way, arriving about #{event.visit.on_the_way_time_label(Time.iso8601(data["arrives_at"]))} (#{ON_THE_WAY_EMAIL.fetch(data["why_not"])})"
    when "text_opened" then "#{{ "reminder" => "Reminder", "scheduled" => "Booking", "cancelled" => "Cancellation" }.fetch(data["text"], "Change")} opened as a text" # NTF-09
    when "reschedule_asked" then "Asked the client to pick a new time" # #584
    else event.kind.humanize
    end
  end
end
