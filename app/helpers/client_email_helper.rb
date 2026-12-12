# #588: wording shared by client-facing emails (ClientMailer's views and layout).
module ClientEmailHelper
  # What happens after a quote is approved (the client page and the "approved" email): the
  # business's own message, else "will be in touch to schedule the work". #651: a repeating quote
  # whose visits are booked says when the next one is instead of "will be in touch".
  def quote_next_steps(quote, business)
    booked = quote.series.next_booked_on if quote.recurring? && quote.approved?
    return business.quote_next_steps unless booked

    on = booked.strftime(booked.year == quote.series.today.year ? "%A, %B %-d" : "%A, %B %-d, %Y")
    which = quote.series.done_count.zero? ? "first" : "next"
    "#{business.quote_approved_message || "#{business.name} has your approval."} Your #{which} visit is booked for #{on}."
  end

  # #651: what approving a repeating quote commits to: "$45.00 each visit · 8 × $45.00 = $360.00",
  # or with no end "$45.00 each visit, until stopped".
  def series_commitment(series, each)
    count = series.planned_count
    count ? "#{money(each)} each visit · #{count} × #{money(each)} = #{money(each * count)}" : "#{money(each)} each visit, until stopped"
  end

  # "Prime Remodel Co." + "." is "Prime Remodel Co.", not "Prime Remodel Co.." (E-MAIL-04).
  def full_stop(text)
    text = text.to_s.rstrip
    text.match?(/[.!?…]\z/) ? text : "#{text}."
  end

  # How the client gets back to the business from this email: replying works only when the email
  # has a Reply-To (the location's or business's email), so "Reply to this email" is said only
  # then; a phone number is offered when there is one. Nil when there's neither.
  #
  #   reach_line("Need to change it?", contact) # => "Need to change it? Reply to this email or call (828) 555-0142."
  def reach_line(lead, contact)
    phone = phone_number(contact.contact_phone).presence
    how = if contact.contact_email.present?
      "Reply to this email#{" or call #{phone}" if phone}"
    elsif phone
      "Call #{phone}"
    end
    return unless how

    how = how.sub(/\A./, &:downcase) if lead.end_with?(",") # "If you think this is wrong, reply …"
    "#{lead} #{how}."
  end

  # The lines under an invoice's amount that say how it fits with the rest of the bill (E-MAIL-01,
  # -08). A final invoice names what earlier invoices already billed (not "a credit", which reads
  # like a refund) and the quote's total; a progress invoice says it's a partial bill and what's
  # left to bill after it.
  def invoice_billing_lines(invoice)
    if invoice.progress?
      summary = invoice.progress_summary or return []
      what = "#{summary[:source].is_a?(Quote) ? "quote" : "job"} #{summary[:source].number}"
      left = summary[:left].positive? ? "Left to bill after this one: #{money(summary[:left])}." : "Nothing is left to bill after this one."
      return [ "This is a partial bill for #{what}. #{left}" ]
    end

    credits = invoice.client_credits
    return [] if credits.empty?

    lines = credits.map { |source, amount| "Already billed: #{money(amount)} on #{source.number}." }
    quote = invoice.quote
    lines << "Total for quote #{quote.number}: #{money(Money.new(quote.progress.totals.work_total, invoice.currency))}." if quote && !quote.recurring?
    lines
  end

  # A visit's job and where it is: "Gutter clean · 12 Oak St, Asheville, NC". A title that already
  # names the street isn't followed by it again (E-MAIL-34): "Gutters at 12 Oak St · Asheville, NC".
  def job_and_place(job, separator: " · ")
    lines = job.property&.address_lines.to_a
    lines = lines.drop(1) if lines.first.present? && job.title.to_s.downcase.include?(lines.first.downcase)
    [ job.title, lines.join(", ").presence ].compact.join(separator)
  end

  # The footer's line: "Reply to this email to reach Prime Remodel Co." with a Reply-To, else nil
  # (the contact details above it say how).
  def reply_footer(sender, contact)
    full_stop("Reply to this email to reach #{sender.name}") if contact.contact_email.present?
  end
end
