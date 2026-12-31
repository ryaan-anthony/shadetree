# NTF-08: Messages' small print.
module ConversationsHelper
  # "2 min", "3 h", "Yesterday", "Mon", "Nov 3": short, for the list; the exact time is on hover.
  def short_ago(time)
    local = time.in_time_zone(Time.zone)
    days = (Time.zone.today - local.to_date).to_i
    text = if time > 1.minute.ago then "Now"
    elsif time > 1.hour.ago then "#{((Time.current - time) / 60).floor} min"
    elsif days.zero? then "#{((Time.current - time) / 3600).floor} h"
    elsif days == 1 then "Yesterday"
    elsif days < 7 then local.strftime("%a")
    else local.strftime(local.year == Time.zone.today.year ? "%b %-d" : "%b %-d, %Y")
    end
    tag.time(text, datetime: time.utc.iso8601, title: l(local))
  end

  def text_day(date)
    { Time.zone.today => "Today", Time.zone.yesterday => "Yesterday" }[date] || friendly_date(date)
  end

  def text_clock(time) = tag.time(time.in_time_zone(Time.zone).strftime("%-I:%M %p"), datetime: time.utc.iso8601)

  # What a text is about, as a link for those who can open it.
  def text_about(text)
    label, path = case (related = text.related)
    when Quote then [ "Quote #{related.number}", staff_quote_path(related) ]
    when QuoteChangeOrder then [ "Quote #{related.quote.number}", staff_quote_path(related.quote) ]
    when Invoice then [ "#{related.kind_label} #{related.number}", staff_invoice_path(related) ]
    when Visit then [ "Visit #{related.when_label}", admin_job_path(related.job) ]
    when Payment then [ "Invoice #{related.invoice.number}", staff_invoice_path(related.invoice) ]
    end
    return unless label

    can?(:office) ? link_to(label, path, class: "font-medium text-ink underline underline-offset-2") : tag.span(label)
  end

  # What became of a text we sent.
  def text_outcome(text)
    case text.status
    when "sent" then safe_join([ "Sent ", text_clock(text.sent_at) ])
    when "sending" then "Sending"
    when "queued" then text.next_attempt_at&.future? && text.attempts.zero? ? safe_join([ "Goes out ", local_time(text.next_attempt_at, year: :auto) ]) : "Sending"
    else tag.span("Not sent", class: "font-semibold text-danger")
    end
  end

  # Under the client's name: today's visit, or their number.
  def conversation_subtitle(client, number)
    visit = Visit.joins(:job).where(jobs: { client_id: client.id }, scheduled_on: Time.zone.today).where.not(status: "cancelled").in_order.first
    return "Visit today, #{visit.time_label}" if visit&.starts_at

    visit ? "Visit today" : (phone_number(number) if number)
  end

  # Why they can't be texted, in words for the box's place.
  def text_problem(problem, client)
    case problem
    when "stopped" then "They replied STOP, so you can't text them. They can text START to change that."
    when "no_number" then "Add a US or Canadian mobile number to text #{client.display_name}."
    else TextMessage::REASONS.fetch(problem)
    end
  end
end
