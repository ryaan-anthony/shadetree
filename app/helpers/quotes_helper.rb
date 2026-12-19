module QuotesHelper
  # QTE-08: whether a technician can send this draft without review right now: it qualifies, the
  # plan has room for its client (#615; no grace send), their email is confirmed (ACC-01), and the
  # client could reach the business (#519). The send page's own checks would refuse a draft that
  # needs a property or has a nameless line (#495, #493), so it doesn't say "send it" then.
  def send_without_review_now?(quote)
    check = without_review_check(quote)
    check&.qualifies? && !quote.needs_property? && quote.unnamed_lines_problem.nil? &&
      current_business.entitlements.allows?(quote) && !current_business.entitlements.over_team_limit? && current_user.can_send_to_clients? && quote.contact_reachable?
  end

  # PLT-25: a money box in the builders, with the document's currency before it, as Record a
  # payment has. discount: true puts "%" after it as well; components.css (.discount-entry) shows
  # the currency for an amount and "%" for a percentage, from the kind chosen beside it.
  def money_box(currency, discount: false, compact: false, extra: nil, &)
    addon = ->(text, kind) { tag.span(text, class: [ "input-addon", ("px-1" if compact), ("discount-#{kind}" if discount) ], "aria-hidden": "true") }
    tag.div(class: [ "input-group", extra ]) do
      safe_join([ addon.(Money.currency(currency).symbol, "amount"), capture(&), (addon.("%", "percent") if discount) ])
    end
  end

  # Where a quote opens for staff: the builder for a draft, its own page once it's sent (QTE-06).
  def staff_quote_path(quote) = quote.editable? ? edit_admin_quote_path(quote) : admin_quote_path(quote)

  # The quote's status for staff (PLT-17's map): expiry counts, and archived quotes say so.
  def quote_status_badge(quote)
    key = quote.display_status # QTE-09: "Closed" once all its work is done or not going ahead
    safe_join([ status_badge(:quote, key), (status_badge(:quote, "archived", dot: false) if quote.archived?) ].compact, " ")
  end

  # The list's date: when it was sent, or for a draft when it was last changed.
  def quote_list_date(quote)
    return local_date(quote.sent_at.in_time_zone(current_business.time_zone).to_date) if quote.sent_at

    safe_join([ "Updated ", local_date_ago(quote.updated_at) ])
  end

  # The client's reason, for a declined quote (from preloaded responses).
  def quote_decline_reason(quote)
    quote.responses.reverse.find { _1.kind == "declined" }&.message if quote.status == "declined"
  end

  # "Not opened" / "Viewed 3×" for a sent quote waiting on the client (QTE-06: an indicator, not a status).
  def quote_viewed_note(quote, views)
    return unless quote.sent? && !quote.expired?

    views.to_i.zero? ? "Not opened" : "Viewed #{views}×"
  end
end
