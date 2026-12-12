# OPS-02: what an operator sees about one business: members, plan and usage, activity counts,
# setup progress and history. Counts and dates only; never a client's name or details.
class Ops::BusinessSummary
  COUNTS = {
    "clients" => "Clients", "quotes_sent" => "Quotes sent", "jobs" => "Jobs", "invoices" => "Invoices", "payments" => "Payments"
  }.freeze

  attr_reader :business

  def initialize(business)
    @business = business
  end

  def entitlements = business.entitlements

  def members = business.business_users.includes(:user).order(Arel.sql("CASE role WHEN 'owner' THEN 0 WHEN 'admin' THEN 1 ELSE 2 END"), :created_at)

  def pending_invitations = as_business { Invitation.pending.count }

  def last_active_at = business.business_users.maximum(:last_active_at)

  def counts
    @counts ||= as_business do
      { "clients" => Client.count, "quotes_sent" => Quote.where.not(sent_at: nil).count, "jobs" => Job.count,
        "invoices" => Invoice.where.not(status: "draft").count, "payments" => Payment.count }
    end
  end

  # ACC-05's checklist, ticked from real data: [done, required].
  def setup_progress
    @setup_progress ||= as_business do
      checklist = SetupChecklist.new(business)
      [ checklist.done_count, checklist.required.size ]
    end
  end

  # BIL-04: the Stripe subscription, and the billing history, newest first.
  def subscription = @subscription ||= as_business { business.subscription }
  def billing_events(limit: 20) = as_business { BillingEvent.recent.limit(limit).to_a }

  # PAY-03: the connected payment account, or the last one if it was disconnected.
  def payment_account = as_business { PaymentAccount.current || PaymentAccount.order(:id).last }

  # #622: what a smaller plan paused, kept for when it goes up again: automations paused over its
  # limit and locations made inactive (deactivated members say why on their own row).
  def paused_automations = as_business { AutomationRule.paused_over_limit.order(:name).to_a }
  def inactive_locations = as_business { Location.inactive.ordered.to_a }

  # Clients served per usage period (BIL-02, #615), newest first.
  def usage_history(count: 6) = entitlements.period.history(count:).map { [ _1, _1.clients_served ] }

  private

  def as_business(&) = Tenancy.with_business(business, &)
end
