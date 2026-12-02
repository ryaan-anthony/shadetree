# QTE-09: the words for where a quote line's work stands (QuoteProgress), on the client's quote
# page and the staff quote page alike.
module QuoteProgressHelper
  # "Booked for Tue, Dec 3", "Done: 5 of 6, Tue, Dec 3", "Billed", "Not going ahead", "To do".
  def work_part_label(part)
    case part.state
    when :to_do then "To do"
    when :booked then "Booked for #{work_date(part.on)}"
    when :done
      shortfall = ": #{QuoteWork.number(part.quantity)} of #{QuoteWork.number(part.of)}" if part.of
      [ "Done#{shortfall}", (work_date(part.on) if part.on) ].compact.join(shortfall ? ", " : " ")
    when :billed then part.of ? "Billed: #{QuoteWork.number(part.quantity)} of #{QuoteWork.number(part.of)}" : "Billed"
    when :not_going_ahead then "Not going ahead"
    end
  end

  # A day on the quote's progress: "Tue, Dec 3", with the year when it isn't this year.
  def work_date(date)
    today = (@business || (current_business if respond_to?(:current_business, true)))&.today || Date.current
    date.strftime(date.year == today.year ? "%a, %b %-d" : "%a, %b %-d, %Y")
  end

  # A line's quantity beside its name, unless it's a plain 1.
  def work_quantity(line) = line.quantity.to_d == 1 && line.unit.blank? ? nil : line.quantity_label
end
