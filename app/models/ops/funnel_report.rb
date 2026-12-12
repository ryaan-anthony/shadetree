# #614: the operator console's funnel for the businesses created in a period: how many went on to
# serve a first client (activation), record a first payment and subscribe, the first steps they
# took on the way, and how their trials ended. Worked out from the businesses' own milestone
# timestamps (Funnel), never from analytics; business-level counts only.
#
#   report = Ops::FunnelReport.new(params)   # from/to: dates (UTC), else days: a PERIODS key (default 30)
#   report.steps    # => [Row(label:, count:, percent:)], percent of businesses created
class Ops::FunnelReport
  Row = Data.define(:key, :label, :count, :percent)

  PERIODS = { "7" => "Last 7 days", "30" => "Last 30 days", "90" => "Last 90 days", "365" => "Last 12 months" }.freeze
  DEFAULT_DAYS = 30

  STEPS = {
    created: "Business created",
    first_client_served_at: "First client served",
    first_payment_recorded_at: "First payment recorded",
    subscribed_at: "Paid" # the subscription's first charge went through, not a card added during the trial
  }.freeze

  # How they served their first client; any of these can come first (quotes are optional, #621).
  FIRST_STEPS = {
    first_quote_sent_at: "First quote sent",
    first_quote_approved_at: "First quote approved",
    first_visit_scheduled_at: "First visit scheduled",
    first_invoice_sent_at: "First invoice sent"
  }.freeze

  attr_reader :from, :to, :days

  def initialize(params, today: Date.current)
    @today = today
    @from = parse_date(params[:from])
    @to = parse_date(params[:to])
    # Dates typed in win over the period list (which always has a choice made).
    @days = (PERIODS.key?(params[:days].to_s) ? params[:days].to_s : DEFAULT_DAYS.to_s) unless @from || @to
    if @days
      @to = today
      @from = today - (@days.to_i - 1)
    end
    @from, @to = @to, @from if @from && @to && @from > @to
  end

  def businesses
    scope = Business.all
    scope = scope.where(created_at: from.beginning_of_day..) if from
    scope = scope.where(created_at: ..to.end_of_day) if to
    scope
  end

  def created = @created ||= businesses.count

  def steps = rows(STEPS)

  # #618 (#621's follow-up to #614): the same funnel split by the workflow each business has now
  # (Requests and Quotes on or off), so activation and paid rates compare across workflows.
  # Business-level counts, in one grouped query; percentages of each workflow's sign-ups.
  WorkflowRow = Data.define(:key, :label, :created, :served, :served_percent, :paid, :paid_percent)

  def workflows
    @workflows ||= begin
      counts = businesses.group(:requests_enabled, :quotes_enabled)
                         .pluck(:requests_enabled, :quotes_enabled, Arel.sql("COUNT(*)"), Arel.sql("COUNT(businesses.first_client_served_at)"),
                                Arel.sql("COUNT(businesses.subscribed_at)"))
                         .each_with_object(Hash.new([ 0, 0, 0 ])) { |(requests, quotes, *n), all| all[Business.workflow_key(requests:, quotes:)] = n }
      Business::WORKFLOWS.map do |key, label|
        created, served, paid = counts[key]
        WorkflowRow.new(key:, label:, created:, served:, served_percent: percent(served, created), paid:, paid_percent: percent(paid, created))
      end
    end
  end

  def first_steps = rows(FIRST_STEPS)

  # Businesses in the period that started a trial, and how it went: paid (whenever, during the
  # trial or after), a card added but not charged yet (Stripe charges it when the trial ends),
  # still trialing, back on Free with the trial over, or something else (comped by an operator,
  # or a first charge failing). Percentages of trials started.
  def trials
    @trials ||= begin
      started = businesses.where.not(trial_plan_id: nil)
      total = started.count
      unpaid = started.where(subscribed_at: nil)
      carded = Tenancy.across_businesses(reason: "operator funnel: trials with a card added (#614)") do
        Subscription.where(status: "trialing").select(:business_id).distinct.pluck(:business_id)
      end
      counts = {
        paid: started.where.not(subscribed_at: nil).count,
        card_added: unpaid.where(id: carded).count,
        trialing: unpaid.where.not(id: carded).where(billing_status: "trialing").count,
        free: unpaid.where(billing_status: "free").where(trial_ends_at: ..Time.current).count
      }
      counts[:other] = total - counts.values.sum
      labels = { paid: "Paid", card_added: "Card added, not charged yet", trialing: "Still on their trial", free: "Moved to Free",
                 other: "Other (comped, or a first charge failing)" }
      { total:, rows: labels.map { |key, label| Row.new(key:, label:, count: counts[key], percent: percent(counts[key], total)) } }
    end
  end

  def period_label
    return "all time" unless from || to

    "#{from ? from.strftime("%b %-d, %Y") : "from the start"} to #{to ? to.strftime("%b %-d, %Y") : "today"}"
  end

  private

  def rows(labels)
    # One query: COUNT(column) counts the businesses where it's set (the keys are fixed column names).
    columns = labels.keys.without(:created)
    counts = columns.zip(Array(businesses.pick(*columns.map { Arel.sql("COUNT(businesses.#{_1})") }))).to_h
    labels.map do |key, label|
      count = key == :created ? created : counts.fetch(key)
      Row.new(key:, label:, count:, percent: percent(count, created))
    end
  end

  def percent(count, total) = total.zero? ? nil : (count * 100.0 / total).round

  # A date in a sensible range (the database refuses far-off years).
  def parse_date(value)
    date = value.present? ? (Date.iso8601(value.to_s) rescue nil) : nil # rubocop:disable Style/RescueModifier
    date if date && (2000..2200).cover?(date.year)
  end
end
