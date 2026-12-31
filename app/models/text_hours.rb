# NTF-07: when automatic texts may go, in the time zone of the place doing the work.
#
#   TextHours.wait_until(at: Time.current, zone:, from: 480, till: 1260)  # => nil (now is fine) or when they start
#
# from and till are minutes after midnight on the clock there, so a daylight saving change moves nothing.
module TextHours
  DAYTIME = [ 8 * 60, 21 * 60 ].freeze
  STEP = 30
  CHOICES = (0..(24 * 60)).step(STEP).to_a.freeze

  module_function

  def wait_until(at:, zone:, from:, till:)
    local = at.in_time_zone(zone)
    now = (local.hour * 60) + local.min
    return if now >= from && now < till

    day = now < from ? local.to_date : local.to_date.next_day
    opens = zone.local(day.year, day.month, day.day, from / 60, from % 60)
    opens if opens > at # when the clocks go back, that time has been once already: they've started
  end

  # What applies to a kind of text for a business: nil for any time. Marketing kinds keep to 8 to 9
  # even so, and to the business's hours within them.
  def for(business, kind)
    chosen = [ business.text_hours_from, business.text_hours_until ] unless business.text_any_time?
    return chosen unless kind.marketing

    from, till = chosen || DAYTIME
    both = [ [ from, DAYTIME.first ].max, [ till, DAYTIME.last ].min ]
    both.first < both.last ? both : DAYTIME
  end
end
