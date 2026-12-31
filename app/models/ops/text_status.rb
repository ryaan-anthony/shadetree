# NTF-06: how texting is going, for the console's home card and Texts page. Counts and times only.
class Ops::TextStatus
  def on? = TextGateway.on?
  def configured? = TextGateway.configured?
  def missing = TextGateway.missing
  def paused? = PlatformSetting.get("texts_paused")
  def per_minute = PlatformSetting.get("texts_per_minute")
  def per_day = PlatformSetting.get("texts_per_day")

  def last_out = @last_out ||= across { sent.maximum(:sent_at) }
  def last_in = @last_in ||= IncomingText.maximum(:received_at)
  def last_checked = TextGatewayHealth.last_checked_at
  def queued = @queued ||= across { TextMessage.unscoped.where(status: %w[queued sending]).count }
  def today = @today ||= TextSender.sent_today
  def waiting_for_us = @waiting_for_us ||= IncomingText.unclear.count

  # Texts that didn't go in the last day because of the gateway, by reason.
  def failures
    @failures ||= across { TextMessage.unscoped.where(status: "not_sent", reason: %w[gateway_down refused uncertain], failed_at: 24.hours.ago..).group(:reason).count }
  end

  def failing? = TextGatewayHealth.failing?

  # The businesses an unclear text could be for: those that texted its number lately, latest first.
  def candidates_for(texts)
    numbers = texts.filter_map(&:number).uniq
    pairs = across { TextMessage.unscoped.went_out.from_a_business.where(number: numbers, attempted_at: IncomingText::REPLY_WINDOW.ago..).group(:number, :business_id).maximum(:attempted_at) }
    businesses = Business.where(id: pairs.keys.map(&:last)).index_by(&:id)
    pairs.sort_by { |_, at| -at.to_f }.group_by { |(number, _), _| number }.transform_values { |rows| rows.map { |(_, id), at| [ businesses[id], at ] } }
  end

  # Those an operator can still give it to: not the one that sent it back.
  def choices_for(text, candidates)
    candidates.fetch(text.number, []).reject { |business, _| business.nil? || business.id == text.returned_by_id }
  end

  private

  def across(&) = TextMessage.across(&)
  def sent = TextMessage.unscoped.where(status: "sent")
end
