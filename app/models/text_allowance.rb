# NTF-07: how many texts a business has this period (UsagePeriod), and how many are gone. A long text
# goes as several and counts as several, as the phone company counts it. Our answers to STOP, START and
# HELP never count. At the limit nothing is charged: notices go by email alone until it resets.
class TextAllowance
  WARN_AT = 80

  attr_reader :business

  def self.for(business) = new(business)

  def initialize(business) = @business = business

  def limit = business.entitlements.limit(:texts)

  def used
    # The business by name: the sender asks while it works across all of them.
    @used ||= Tenancy.with_business(business) do
      TextMessage.where(business_id: business.id).merge(TextMessage.went_out).merge(TextMessage.from_a_business).where(attempted_at: period.range).sum("COALESCE(parts, 1)").to_i
    end
  end

  def remaining = limit && [ limit - used, 0 ].max
  def used_up? = !limit.nil? && used >= limit
  def resets_on = period.resets_on
  def period = @period ||= UsagePeriod.for(business)

  # 0, 80 or 100: what its owners are told about, once each a period.
  def level
    return 0 if limit.nil? || limit.zero?

    used_up? ? 100 : (used * 100 >= limit * WARN_AT ? WARN_AT : 0)
  end

  # After a text went: tells the owners the first time it reaches each level in a period. A raised
  # allowance lowers the level, so they hear again when that one runs out.
  def self.notice!(business)
    allowance = self.for(business)
    level, starts = allowance.level, allowance.period.starts_at
    told = Business.transaction do
      row = Business.lock.find(business.id)
      before = row.text_notice_period == starts ? row.text_notice_level : 0
      row.update_columns(text_notice_period: starts, text_notice_level: level) if before != level || row.text_notice_period != starts
      level > before
    end
    return unless told

    resets = I18n.l(allowance.resets_on, format: "%b %-d")
    count = ->(number) { ActiveSupport::NumberHelper.number_to_delimited(number) }
    title = level == 100 ? "You've used all your texts until #{resets}" : "You've used #{count.(allowance.used)} of your #{count.(allowance.limit)} texts"
    body = level == 100 ? "Clients still get emails, and you can still answer anyone who texts you." : "They reset on #{resets}. After the last one, clients get emails only."
    NotificationType.deliver("text_allowance", business:, title:, body:, path: Rails.application.routes.url_helpers.admin_text_settings_path)
  end
end
