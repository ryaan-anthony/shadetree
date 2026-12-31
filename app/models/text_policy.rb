# NTF-07: whether a business may send a client this text now. TextMessage asks when it's queued, and
# TextSender again just before it goes, since a plan, a choice or a yes can change while it waits.
#
# available?: the plan includes texts and is being paid for (or given): a trial's texts would go to
# real people before anyone knows who the business is. Shadetree can switch it on for one business
# (the console's features), trial or not.
module TextPolicy
  PAID = NewAccountLimits::PAID
  ANSWER_WITHIN = 1.day    # someone who just wrote in is answered, allowance or not
  CONVERSATION = 90.days   # and their writing in is their yes to an answer

  module_function

  def available?(business)
    override = business.plan_overrides.dig("features", "sms")
    allowed = override.nil? ? business.entitlements.feature?(:sms) && business.billing_status.in?(PAID) : override == true
    allowed && TextGateway.on?
  end

  # Whether to mention texts to this business at all: not until some plan on sale has them, nor while
  # they're switched off.
  def offered?(business)
    available?(business) || ((business.entitlements.feature?(:sms) || Plan.listed.any? { _1.features["sms"] }) && TextGateway.on?)
  end

  # The reason it can't go (TextMessage::REASONS), or nil.
  def refusal(text)
    return "no_client" if text.client.nil?
    return "not_on_plan" unless available?(text.business)
    return "blocked" if TextBlock.on?(text.business, text.number)
    return "kind_off" unless TextKind.fetch(text.kind).on?(text.business)
    return "no_consent" unless agreed?(text)
    return "not_scheduled" unless text.client.scheduled_with? || answering?(text, CONVERSATION)

    "allowance_used" if TextAllowance.for(text.business).used_up? && !answering?(text, ANSWER_WITHIN)
  end

  def agreed?(text)
    theirs = ClientContactMethod.exists?(client_id: text.client_id, kind: "phone", normalized: text.number)
    theirs && (TextConsent.active.exists?(client_id: text.client_id, number: text.number) || answering?(text, CONVERSATION))
  end

  # A reply to someone who texted this business from this number lately.
  def answering?(text, within)
    text.kind.in?(TextKind::ANSWERS) && IncomingText.exists?(business_id: text.business_id, number: text.number, status: "received", received_at: within.ago..)
  end

  # When it may go, if that's later: automatic texts keep to the business's hours. What a person just
  # sent isn't held, nor the reply to a client who's awake enough to text, nor is news of a visit that begins before the hours do.
  def hold_until(text, at: Time.current)
    return if text.automatic? || text.sent_by_id || text.kind == TextKind::AUTO_REPLY || !TextKind.known?(text.kind)

    from, till = TextHours.for(text.business, TextKind.fetch(text.kind)) || return
    opens = TextHours.wait_until(at:, zone: zone(text), from:, till:) or return
    opens unless text.visit_at&.between?(at, opens)
  end

  # The clock at the location doing the work.
  def zone(text)
    place = text.related.is_a?(Visit) ? text.related.place : text.related.try(:location)
    (place || text.business).time_zone
  end
end
