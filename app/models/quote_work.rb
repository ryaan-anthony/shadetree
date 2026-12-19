# JOB-09: how a quote's work is shared among its jobs. Each job holds a claim on the quote lines
# it does (JobClaim); a quote line's claimed_quantity is the sum of its live claims, and the
# database refuses more than the line's quantity, so two people can't both take the same trees.
#
# Lock order, everywhere a claim or Not going ahead changes (here, PAY-06, QTE-09, QTE-10, JOB-11): the quote, its
# jobs by id, then the quote's lines by id. Work entries take only the job's lock (they don't
# claim), and visits the job's then their own, so nothing waits on a lock earlier in the order.
#
# A job takes what staff pick, and asking for more than is free is refused.
module QuoteWork
  # Refused: the lines named didn't have that much to do. The transaction rolls back.
  class Refused < StandardError; end
  # #587: Complete with a done quantity past DocumentLine::LARGE_QUANTITY asks first.
  class LargeUnconfirmed < Refused; end

  # #587: as on a line (DocumentLine): under a million, and not so small it's stored as 0.
  MAX_QUANTITY = 1_000_000

  module_function

  # Takes the locks in order and returns the quote's lines, fresh, by id. The quote row and the
  # jobs are locked without reloading, so a record with unsaved changes keeps them.
  def lock!(quote_id, jobs: [])
    Quote.where(id: quote_id).lock.pluck(:id)
    Job.where(id: Array(jobs).map { _1.is_a?(Job) ? _1.id : _1 }).order(:id).lock.pluck(:id)
    QuoteLineItem.where(quote_id:).order(:id).lock.to_a.index_by(&:id)
  end

  # Moves a line's claimed quantity by delta. The check backs up the callers' own test: a
  # violation rolls back to the savepoint and is reported as a refusal naming the line.
  def bump!(line, delta)
    return if delta.zero?

    QuoteLineItem.transaction(requires_new: true) do
      QuoteLineItem.where(id: line.id).update_all([ "claimed_quantity = claimed_quantity + ?", delta ])
    end
    line.reload # for later checks in this transaction (the column is read-only to saves)
  rescue ActiveRecord::CheckViolation
    raise Refused, refusal(line.reload, delta)
  end

  # Claims `quantity` of a locked line for a job (more of it when the job already has some).
  def claim!(job, line, quantity, job_line: nil)
    quantity = quantity.to_d
    raise Refused, refusal(line, quantity) if quantity > line.to_do_quantity

    claim = job.claims.find_or_initialize_by(quote_line_item: line)
    claim.quantity = claim.quantity.to_d + quantity
    claim.job_line_item ||= job_line
    claim.save!
    bump!(line, quantity)
    claim
  end

  # A job line's quantity changed on an open job (the job form): its claim follows, taking free
  # quantity or freeing the difference. Past what's free is refused (that needs a change order,
  # QTE-10).
  # Lowering a line that's still past what it can claim (an old line above the quote) is allowed:
  # only an increase is refused.
  def follow!(job_line, lines)
    claim = job_line.claim
    return unless claim && (line = lines[claim.quote_line_item_id])

    wanted = job_line.quantity.to_d
    held = claim.quantity.to_d
    if wanted > held + line.to_do_quantity
      raise Refused, refusal(line, wanted - held) if wanted > job_line.quantity_before_last_save.to_d

      wanted = held + line.to_do_quantity
    end
    claim.update!(quantity: wanted)
    bump!(line, wanted - held)
  end

  # A quote line removed from an open job: what it held is to do again.
  def unclaim!(claim, lines)
    line = lines.fetch(claim.quote_line_item_id)
    bump!(line, -claim.quantity.to_d)
    claim.delete
  end

  # PAY-06's direct billing: an invoice line that's the final bill of a quote line with no job
  # claims what's free of it, up to its quantity, so no job can take that work; a draft's autosave
  # moves the claim with the line's quantity. The caller holds the quote's lock (WorkBilling, or
  # the invoice's save).
  def claim_direct!(invoice_line)
    line = lock!(invoice_line.quote_line_item.quote_id).fetch(invoice_line.quote_line_item_id)
    quantity = [ invoice_line.quantity.to_d, line.to_do_quantity ].min
    return unless quantity.positive?

    JobClaim.create!(business: invoice_line.business, quote_line_item: line, invoice_line_item: invoice_line, quantity:)
    bump!(line, quantity)
  end

  # Raising takes what's free (the invoice refuses more, so the line never bills more than its
  # claim); lowering frees the rest only on a draft never sent: a sent invoice's work stays held
  # until it's voided (owner, 2026-11-23).
  def follow_direct!(claim, wanted)
    line = lock!(claim.quote_line_item.quote_id).fetch(claim.quote_line_item_id)
    wanted = [ wanted.to_d, claim.quantity.to_d + line.to_do_quantity ].min
    wanted = [ wanted, claim.quantity.to_d ].max if claim.invoice_line_item.invoice.sent_at
    bump!(line, wanted - claim.quantity.to_d)
    claim.update!(quantity: wanted)
  end

  # A claim with no job is freed when its invoice line is deleted (a draft deleted, a line removed)
  # and stops being live when the invoice is voided (`keep`), so the quote's lines stay reconciled.
  def release_direct!(claims, keep: false)
    claims = claims.where(job_id: nil).includes(:quote_line_item).to_a
    claims.group_by { _1.quote_line_item.quote_id }.each do |quote_id, held|
      lines = lock!(quote_id)
      held.sort_by(&:quote_line_item_id).each do |claim|
        bump!(lines.fetch(claim.quote_line_item_id), -claim.quantity.to_d)
        claim.delete unless keep
      end
      refresh!(quote_id) if keep # QTE-09: a sent direct bill voided reopens it (a draft never closed it)
    end
  end

  # QTE-09: the quote's "2 of 3 done" and Closed follow its work. The caller holds its lock.
  def refresh!(quote_id, by: nil) = Quote.find_by(id: quote_id)&.refresh_progress!(by:)

  # Cancelling: the job's claims stop being live, so their quantities are to do again. The claims
  # are kept for a reopen.
  def release!(job, lines)
    job.claims.sort_by(&:quote_line_item_id).each { bump!(lines.fetch(_1.quote_line_item_id), -_1.quantity.to_d) }
  end

  # Reopening a cancelled job: it takes back what it held, refused while any of it is in another
  # job (or billed directly), or marked not going ahead (QTE-09).
  def reclaim!(job, lines)
    claims = job.claims.sort_by(&:quote_line_item_id)
    short = claims.select { _1.quantity.to_d > lines.fetch(_1.quote_line_item_id).to_do_quantity }
    if short.any?
      dropped = short.any? { lines.fetch(_1.quote_line_item_id).not_going_ahead? }
      raise Refused, "#{job.number} can't be reopened while its work is in another job#{" or marked not going ahead" if dropped}. " +
                     short.map { refusal(lines.fetch(_1.quote_line_item_id), _1.quantity) }.join(" ")
    end

    claims.each { bump!(lines.fetch(_1.quote_line_item_id), _1.quantity.to_d) }
  end

  # QTE-09: marks `quantity` of a locked line's to-do work "Not going ahead", with the note the
  # client sees. `replace_note`: the note becomes this one, blank clearing it (the mark dialog,
  # which starts from the line's note); else a blank note keeps the one it has (cancelling a job).
  # The check backs up the test, as for claims.
  def drop!(line, quantity, note: nil, replace_note: false)
    quantity = check_quantity!(line.name, quantity)
    raise Refused, "Choose how much isn't going ahead." unless quantity.positive?
    raise Refused, "#{line.name.presence || "Item"}: #{number(line.to_do_quantity)} of #{number(line.quantity)} to do, not #{number(quantity)}." if quantity > line.to_do_quantity

    move_dropped!(line, quantity, note:, clear: replace_note && note.to_s.strip.empty?)
  end

  # QTE-09: undoes it: the line's work marked not going ahead is to do again (it's never in a job).
  def restore!(line)
    quantity = line.not_going_ahead_quantity.to_d
    raise Refused, "#{line.name.presence || "Item"} has nothing marked not going ahead." unless quantity.positive?

    move_dropped!(line, -quantity, note: nil, clear: true)
    quantity
  end

  # QTE-09: cancelling a job with "Not going ahead": what it held (just freed by release!) is dropped.
  def drop_released!(job, lines, note: nil)
    job.claims.sort_by(&:quote_line_item_id).filter_map do |claim|
      next unless claim.quantity.to_d.positive?

      line = lines.fetch(claim.quote_line_item_id)
      move_dropped!(line, claim.quantity.to_d, note:)
      [ line, claim.quantity.to_d ]
    end
  end

  def move_dropped!(line, delta, note:, clear: false)
    note = note.to_s.strip.presence
    raise Refused, "Keep the note to #{QuoteLineItem::NOTE_LIMIT} characters." if note && note.length > QuoteLineItem::NOTE_LIMIT

    QuoteLineItem.transaction(requires_new: true) do
      updates = [ "not_going_ahead_quantity = not_going_ahead_quantity + ?", delta ]
      if clear then updates = [ "#{updates[0]}, not_going_ahead_note = NULL", delta ]
      elsif note then updates = [ "#{updates[0]}, not_going_ahead_note = ?", delta, note ]
      end
      QuoteLineItem.where(id: line.id).update_all(updates)
    end
    line.reload
  rescue ActiveRecord::CheckViolation
    raise Refused, refusal(line.reload, delta)
  end

  # Completing: each line's quantity becomes what was done, and what it booked is kept for a
  # reopen. A claim never shrinks (a shortfall isn't freed); more done than booked claims free
  # quantity (kept apart as the claim's extra). QTE-10: more than the quote has is done work the
  # client hasn't approved: the line takes what the quote has, and the rest is returned
  # ({ quote line id => quantity }) for the overrun change order. A legacy line already past the
  # quote keeps what it booked.
  # #587: each quantity takes a line's bounds; one past DocumentLine::LARGE_QUANTITY that isn't
  # what was booked needs `confirm_large` ("Yes, these are right" in the dialog).
  def confirm!(job, done, lines, confirm_large: false)
    large = job.line_items.filter_map do |job_line|
      quantity = check_quantity!(job_line.name, done.fetch(job_line.id, job_line.quantity))
      raise Refused, "#{job_line.name}: what was done can't be less than zero." if quantity.negative?

      "#{ActiveSupport::NumberHelper.number_to_delimited(number(quantity))} for #{job_line.name}" if quantity > DocumentLine::LARGE_QUANTITY && quantity != job_line.quantity.to_d
    end
    raise LargeUnconfirmed, "Is #{large.to_sentence} right? Check “Yes, these are right” and complete it again." if large.any? && !confirm_large

    overrun = {}
    job.line_items.each do |job_line|
      quantity = done.fetch(job_line.id, job_line.quantity).to_d.round(4, BigDecimal::ROUND_HALF_UP)

      if (claim = job_line.claim) && (line = lines[claim.quote_line_item_id]) && quantity > claim.quantity.to_d
        extra = quantity - claim.quantity.to_d
        if extra > line.to_do_quantity && quantity > job_line.quantity.to_d
          room = [ claim.quantity.to_d + line.to_do_quantity, job_line.quantity.to_d ].max
          overrun[line.id] = quantity - room
          claim.update!(overrun_quantity: claim.overrun_quantity.to_d + overrun[line.id]) # kept until the client answers
          quantity = room
          extra = quantity - claim.quantity.to_d
        end
        taken = [ extra, line.to_do_quantity ].min
        claim.update!(quantity: claim.quantity.to_d + taken, extra_quantity: claim.extra_quantity.to_d + taken)
        bump!(line, taken)
      end
      job_line.update_columns(quantity:, booked_quantity: job_line.quantity, updated_at: Time.current)
    end
    overrun
  end

  # Reopening a completed job: its lines go back to what they booked, and what completion took for
  # more done than booked is free again.
  def restore_booked!(job, lines)
    job.line_items.each do |job_line|
      job_line.update_columns(quantity: job_line.booked_quantity, booked_quantity: nil, updated_at: Time.current) if job_line.booked_quantity
      claim = job_line.claim
      claim.update!(overrun_quantity: 0) if claim && claim.overrun_quantity.to_d.positive? # completing again records it again (QTE-10)
      next unless claim&.extra_quantity.to_d.positive? && (line = lines[claim.quote_line_item_id])

      bump!(line, -claim.extra_quantity.to_d)
      claim.update!(quantity: claim.quantity.to_d - claim.extra_quantity.to_d, extra_quantity: 0)
    end
  end

  # The picker's ticked rows ({ line key => { take:, quantity: } }) as { quote line id => quantity },
  # by the lines' keys within this quote: another quote's (or business's) lines aren't found.
  def picks_from(quote, rows)
    return {} unless rows.respond_to?(:key?)

    quote.line_items.each_with_object({}) do |line, picks|
      row = rows[line.key]
      next unless row.respond_to?(:key?) && ActiveModel::Type::Boolean.new.cast(row[:take])

      picks[line.id] = row[:quantity].to_s.strip.presence || "0"
    end
  end

  # #587: a quantity typed for a line's work, as a number, refused past what a line can hold or
  # below what's kept (it would be stored as 0).
  def check_quantity!(name, quantity)
    quantity = quantity.to_d
    raise Refused, "#{name.presence || "Item"}: #{number(quantity)} is too large. Use less than 1,000,000." if quantity.abs >= MAX_QUANTITY
    raise Refused, "#{name.presence || "Item"}: #{quantity.abs.to_s("F")} is too small. Use at least #{DocumentLine::MIN_QUANTITY.to_s("F")}." if quantity.nonzero? && quantity.abs.round(4).zero?

    quantity
  end

  # "Tree removal: 4 of 10 to do (J-0002 has 6), not 5."
  def refusal(line, wanted)
    held = line.claims.live.where.not(job_id: nil).includes(:job).order(:job_id).map { "#{_1.job.number} has #{number(_1.quantity)}" }
    held << "#{number(line.not_going_ahead_quantity)} not going ahead" if line.not_going_ahead? # QTE-09
    "#{line.name.presence || "Item"}: #{number(line.to_do_quantity)} of #{number(line.quantity)} to do" \
      "#{" (#{held.to_sentence})" if held.any?}, not #{number(wanted)}."
  end

  def number(value) = value.to_d.round(4).to_s("F").sub(/\.?0+\z/, "")
end
