# Display helpers for money and time (ADR 0013). Staff requests run in the current business's
# zone (Admin::BaseController), so times passed here are shown in that zone.
#
# Dates (PLT-05 conventions): records, documents and emails always carry the year, as they're
# read later. Staff pages that look at now (today, this week, what's coming up) drop it while
# it's this year: friendly_date, or local_date/local_time with year: :auto. Pages with times on
# one day name the zone once ("Times in #{time_zone_label}"), never on each time.
module FormattingHelper
  YEARLESS = { date: { default: "%b %-d", long: "%A, %B %-d", weekday: "%a, %b %-d" },
               time: { default: "%b %-d, %-l:%M %p" } }.freeze
  # money(quote.total) => "$1,250.00"; nil renders blank.
  def money(amount, zero: nil)
    amount&.format(display_zero_as: zero)
  end

  # PLT-18: a line's quantity and unit price, as staff pages show it under the line's name:
  # "2 visits × $45.00", or just "2 visits" when it has no price yet. (The client document keeps
  # its Qty and Price columns.)
  def line_quantity(line)
    safe_join([ line.quantity_label, (money(line.unit_price) if line.unit_price) ].compact, " × ")
  end

  # local_time(visit.starts_at)               => "Mar 8, 2026, 9:00 AM"
  # local_time(visit.starts_at, format: :time) => "9:00 AM"
  # Wrapped in <time datetime="…UTC…"> so the exact instant is machine-readable.
  # year: :auto leaves the year off a time in this year (see above).
  def local_time(time, format: :default, zone: Time.zone, year: true)
    return if time.nil?

    local = time.in_time_zone(zone)
    text = year == :auto && local.year == today_for_dates.year && (pattern = YEARLESS[:time][format]) ? local.strftime(pattern) : l(local, format:)
    tag.time(text, datetime: time.utc.iso8601)
  end

  # local_time_ago(notification.created_at) => "3 days ago", with the exact local time as a
  # tooltip (also the accessible description, so screen readers get it once) and in the
  # datetime attribute. PLT-18: only in activity feeds
  # (timelines, History, Notifications, Home's lists); tables and other lists use local_date_ago.
  def local_time_ago(time, zone: Time.zone)
    return if time.nil?

    tag.time("#{time_ago_in_words(time)} ago", datetime: time.utc.iso8601, title: l(time.in_time_zone(zone)))
  end

  # PLT-18: when something happened, outside activity feeds: the absolute date ("Nov 19, 2026"),
  # with how long ago on hover. time_of_day: true adds the time ("Nov 19, 2026, 9:00 AM").
  def local_date_ago(time, time_of_day: false, zone: Time.zone)
    return if time.nil?

    local = time.in_time_zone(zone)
    tag.time(time_of_day ? l(local) : l(local.to_date), datetime: time.utc.iso8601, title: "#{time_ago_in_words(time)} ago")
  end

  # Date-only values (due dates, closures) have no zone and are never shifted.
  def local_date(date, format: :default, year: true)
    return if date.nil?
    return friendly_date(date, format:, year:) if year != true

    tag.time(l(date.to_date, format:), datetime: date.to_date.iso8601)
  end

  # phone_number("2155551212")      => "(215) 555-1212" (a business in the US or Canada)
  # phone_number("+1 215-555-1212") => "(215) 555-1212" (anywhere)
  # phone_number("0412 345 678")    => "0412 345 678"
  # North American numbers get the usual format (an extension follows as typed); anything else
  # (international numbers, vanity numbers, fictional 555-01xx ones) is shown as typed.
  # phone_number("215-555-1212 ext 4") => "(215) 555-1212 ext 4": the extension kept as typed.
  # business: whose country decides, where there's no current business (PDFs).
  def phone_number(value, business: nil)
    text = value.to_s.strip
    number = phone_number_part(text)
    extension = text.delete_prefix(number).strip.presence
    digits = north_american_digits(number, business) unless number.match?(/[a-z]/i)
    digits ? [ "(#{digits[0, 3]}) #{digits[3, 3]}-#{digits[6, 4]}", extension ].compact.join(" ") : text.presence
  end

  # PLT-18: a client's email or phone as staff read it: a phone in the phone format above, an
  # email as typed.
  def contact_value(method)
    return if method.nil?

    method.phone? ? phone_number(method.value) : method.value
  end

  # What the client picker gets for a client (Client#as_picker_json), its contact formatted.
  def client_picker_json(client) = client.as_picker_json.merge(contact: contact_value(client.primary_contact))

  PHONE_MIN_DIGITS = 7
  PHONE_MAX_DIGITS = 15 # E.164
  KEYPAD = %w[ABC DEF GHI JKL MNO PQRS TUV WXYZ].each_with_index.to_h { |letters, index| [ letters, (index + 2).to_s ] }.freeze

  # The tel: href, or nil when there's no single number to dial (fewer than 7 digits, "call us",
  # or more than 15, like two numbers in one field). Text before the first digit or + is a label
  # ("Office: ") and is skipped.
  # Extensions are left off (from x, ext, #, comma or semicolon) and vanity letters become keypad
  # digits ("1-800-GOT-JUNK" => tel:+18004685865). North American numbers get +1 and ten digits.
  # Other countries are best effort: a leading + is kept and the rest is digits, but a trunk 0
  # isn't removed, and ten digits without a + are taken as a US number.
  def phone_href(value)
    number = phone_number_part(value.to_s.strip)[/[\d+].*/m].to_s # letters only count after the number starts
    keyed = number.upcase.gsub(/[A-Z]/) { |letter| KEYPAD.find { |letters, _| letters.include?(letter) }.last }
    digits = keyed.gsub(/\D/, "")
    return unless digits.length.between?(PHONE_MIN_DIGITS, PHONE_MAX_DIGITS)

    us = north_american_digits(keyed)
    us ? "tel:+1#{us}" : "tel:#{keyed.start_with?("+") ? "+" : ""}#{digits}"
  end

  # A tel: link showing the formatted number (or the block's content); plain text when there's
  # nothing to dial.
  def phone_link(value, **attributes, &)
    return if value.blank?

    href = phone_href(value)
    return (block_given? ? capture(&) : phone_number(value)) unless href

    block_given? ? link_to(href, **attributes, &) : link_to(phone_number(value), href, **attributes)
  end

  # friendly_date(Date.new(2026, 11, 20))                 => "Friday, November 20" (this year)
  # friendly_date(Date.new(2027, 1, 4), format: :weekday) => "Mon, Jan 4, 2027"
  # year: :auto (the default) shows it only outside this year; false never (today and this
  # week's pages, where a week can span New Year); true always (an ambiguous context).
  def friendly_date(date, format: :long, year: :auto)
    return if date.nil?

    date = date.to_date
    pattern = YEARLESS[:date].fetch(format) { raise ArgumentError, "Unknown date format #{format.inspect}" }
    show_year = year == :auto ? date.year != today_for_dates.year : year
    tag.time(date.strftime(show_year ? "#{pattern}, %Y" : pattern), datetime: date.iso8601)
  end

  # "Eastern Time (US & Canada)": a zone by the name people pick it by in Settings.
  def time_zone_label(zone = Time.zone)
    zone = ActiveSupport::TimeZone[zone] unless zone.is_a?(ActiveSupport::TimeZone)
    ActiveSupport::TimeZone::MAPPING.key(zone.tzinfo.identifier) || zone.name.split("/").last.tr("_", " ")
  end

  # #646: a page that says "Times in UTC" (a business that never set its zone) also says how to
  # fix it: a link to Settings for those who can change it. Nil for any other zone.
  #   safe_join([ "Times in #{time_zone_label(zone)}.", time_zone_fix(zone) ], " ")
  def time_zone_fix(zone)
    zone = ActiveSupport::TimeZone[zone.to_s] unless zone.is_a?(ActiveSupport::TimeZone)
    return unless zone && zone.tzinfo.identifier.in?(Business::UTC_ZONES)

    if can?(:business_settings)
      link_to "Set your time zone", edit_admin_business_path(anchor: "business_timezone"), class: "time-zone-fix font-medium text-ink underline"
    else
      tag.span("The owner can set your time zone in Settings.", class: "time-zone-fix")
    end
  end

  # #289: a file's name as staff read it in a list: long names (a stock photo's
  # "close-up-upside-down-dead-cricket-…-284754777.webp") are shortened in the middle, keeping
  # the start and the end. The file itself keeps its name; title and aria-label give it in full.
  # Counted in characters as people see them (grapheme clusters), and a long "extension" (a name
  # with a dot in it, like "Estimate.Nov 20 final") isn't treated as one.
  #   attachment_name(file)  # => "close-up-upside-down-…284754777.webp"
  def attachment_name(file, max: 36)
    chars = file.filename.to_s.grapheme_clusters
    return chars.join if chars.length <= max

    ext = File.extname(chars.join)
    ext = "" if ext.length > 8
    tail = chars[(chars.length - ext.grapheme_clusters.length - 9)..].join
    head = [ max - tail.grapheme_clusters.length - 1, 1 ].max
    "#{chars.first(head).join}…#{tail}"
  end

  # A name that ends a sentence, with one full stop (#486): a business called "Greenline Lawn Co."
  # reads "Welcome to Greenline Lawn Co.", never "Co..". Also for names ending in "!", "?" or
  # "…"; trailing spaces (a non-breaking one too) are dropped first, and no name gives "".
  #   sentence_end("Greenline Lawn Co.") # => "Greenline Lawn Co."
  #   sentence_end("Marge Hill")         # => "Marge Hill."
  def sentence_end(name) = FormattingHelper.sentence_end(name)
  def self.sentence_end(name)
    name = name.to_s.sub(/[[:space:]]+\z/, "")
    return "" if name.empty?

    ends_sentence?(name) ? name : "#{name}."
  end

  # Whether text already ends a sentence, so a full stop after it would double up.
  def self.ends_sentence?(text) = text.to_s.match?(/[.!?…]\z/)

  # A link to a staff-side file, its long name shortened (#289).
  def attachment_link(file, **options)
    name = file.filename.to_s
    link_to attachment_name(file), rails_blob_path(file, disposition: "inline"), title: name, "aria-label": name, target: "_blank", rel: "noopener", **options
  end

  private

  # The part of a phone number that's dialled: everything before an extension marker.
  def phone_number_part(text)
    text.split(/[#,;]|(?:\b|(?<=\d))(?:ext(?:ension)?\.?|x)\s*\d/i, 2).first.to_s.strip
  end

  # The ten digits of a North American number, or nil: +1 numbers, or 10 (or 1 + 10) digits for a
  # business in the US or Canada, whose area code and exchange start with 2-9 (#289: an
  # Australian 0412 345 678 is left as typed).
  def north_american_digits(text, business = nil)
    digits = text.gsub(/\D/, "")
    ten = if text.start_with?("+") then (digits[1..] if digits.length == 11 && digits.start_with?("1"))
    elsif !north_american_business?(business) then nil
    elsif digits.length == 11 && digits.start_with?("1") then digits[1..]
    elsif digits.length == 10 then digits
    end
    ten if ten&.match?(/\A[2-9]\d\d[2-9]/)
  end

  def north_american_business?(business = nil)
    business ||= (current_business if respond_to?(:current_business, true)) || (@business if defined?(@business))
    business.respond_to?(:country) && business.country.to_s.upcase.in?(%w[US CA])
  end

  def today_for_dates = (respond_to?(:current_business, true) && current_business&.today) || Time.zone.today
end
