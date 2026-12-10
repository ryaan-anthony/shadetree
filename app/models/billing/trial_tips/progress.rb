# #617: what the mid-trial email says: the business's work so far, following its workflow (#621:
# no quote figures with Quotes off), and the first feature of the trial's plan, among those Free
# lacks, that it hasn't tried yet. Plain values, worked out under the business's tenancy.
class Billing::TrialTips::Progress
  # The order features are suggested in; one that Free also has, or the trial's plan lacks, is left out.
  FEATURES = %w[automations message_templates custom_roles remove_powered_by].freeze

  attr_reader :business

  def initialize(business) = @business = business

  # { quotes_sent:, quotes_approved:, jobs:, invoices_sent:, payments: }; the quote counts only with Quotes on.
  def activity
    @activity ||= Tenancy.with_business(business) do
      counts = {}
      if business.quotes_on?
        counts[:quotes_sent] = UsageEvent.where(kind: "quote_sent").count
        counts[:quotes_approved] = Quote.where(status: "approved").count
      end
      counts.merge(jobs: Job.count, invoices_sent: UsageEvent.where(kind: "invoice_sent").count, payments: Payment.count)
    end
  end

  def anything? = activity.values.any?(&:positive?)

  # The feature key to suggest, or nil when every one has been tried.
  def untried_feature
    return @untried_feature if defined?(@untried_feature)

    lost = Billing::PlanChanges.new(from: business.trial_plan || business.plan, business:).features.map(&:key)
    @untried_feature = Tenancy.with_business(business) { FEATURES.find { lost.include?(_1) && !tried?(_1) } }
  end

  private

  # "No Powered by Shadetree" is on by itself during the trial, so it's never "tried" and comes last.
  def tried?(feature)
    case feature
    when "automations" then AutomationRule.exists?
    when "message_templates" then MessageTemplate.exists?
    when "custom_roles" then Role.exists?
    else false
    end
  end
end
