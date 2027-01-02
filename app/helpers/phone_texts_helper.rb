# NTF-09: texts go from the business's own phone. These open its messages app, filled in.
module PhoneTextsHelper
  # The text just made, to open (once, by itself) and to open again or scan.
  def ready_text = @ready_text ||= flash[:phone_text]&.symbolize_keys

  # "sms:+15125550100?&body=Hi%20Maria" (the "?&" is what both iPhone and Android read), or nil for a
  # number that can't be texted.
  def sms_href(number, body = nil)
    digits = phone_href(number)&.delete_prefix("tel:") or return
    body.present? ? "sms:#{digits}?&body=#{ERB::Util.url_encode(body)}" : "sms:#{digits}"
  end

  # What a waiting text is about, for a row: "Visit tomorrow, 8–10 am", "INV-0012, $145.00, 5 days late".
  def text_to_send_label(text)
    first, *more = text.visits
    case text.kind
    when "invoice_late" then "#{text.invoice.number}, #{money(text.invoice.balance)}, #{pluralize((current_business.today - text.invoice.due_on).to_i, "day")} late"
    when "reminder" then "#{first.job.title}, #{first.time_label.delete_prefix("Arrive ")}"
    else "#{{ "scheduled" => "Booked", "cancelled" => "Cancelled" }.fetch(text.kind, "Changed")}: #{first.when_label}#{" and #{more.size} more" if more.any?}"
    end
  end

  # The same text as a code to scan with the phone, for someone at a computer.
  def sms_qr_svg(href)
    svg = RQRCode::QRCode.new(href, level: :l).as_svg(module_size: 4, use_path: true, viewbox: true, svg_attributes: { role: "img", "aria-label": "Code to scan with your phone" })
    svg.html_safe # rubocop:disable Rails/OutputSafety -- drawn by the gem from squares; the text itself isn't in it
  end
end
