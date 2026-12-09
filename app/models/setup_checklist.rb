# ACC-05: the steps a new owner takes from an empty business to a first quote sent (#289), or with
# Quotes off (#621) to a first job booked, invoiced and paid, then
# a few optional ones that never hold it open (#482, #498, #502), each ticked from real data
# (never a stored checkbox), linking into the real feature with from=setup so it returns here.
#
#   checklist = SetupChecklist.new(business)
#   checklist.steps      # => [SetupChecklist::Step, ...]
#   checklist.complete?  # every required step done
class SetupChecklist
  Step = Data.define(:key, :title, :text, :done, :optional, :action)

  def initialize(business, membership: nil)
    @business = business
    @membership = membership
  end

  # #289: services, a client and the first quote sent are required. The phone or email a quote
  # needs comes first inside the quote step; branding is in Settings (and the ACC-08 tour points
  # there). Optional steps show below them and never hold "setup complete": online payments
  # (#482), the request form (#498) and opening hours (#502).
  def steps
    @steps ||= [
      Step.new(key: "services", title: "Add your services and prices", text: services_text, done: priced_services?, optional: false,
               action: services_action),
      Step.new(key: "client", title: "Add a client", text: "A name and a phone number or email is enough.", done: Client.exists?, optional: false,
               action: "Add a client"),
      *first_work_steps,
      (Step.new(key: "payments", title: "Get paid online", text: payments_text, done: business.accepts_online_payments?, optional: true,
                action: payments_action) if payments_available?),
      (Step.new(key: "requests", title: "Take requests online", text: requests_text, done: business.request_form_enabled?, optional: true,
                action: "Turn it on") if business.requests_on?), # #621
      Step.new(key: "hours", title: "Set your hours", text: "So the schedule can warn you about visits on days you're closed.",
               done: business.hours.set?, optional: true, action: "Set your hours")
    ].compact
  end

  def required = steps.reject(&:optional)
  def optional = steps.select(&:optional)
  def done_count = required.count(&:done)
  def complete? = required.all?(&:done)

  # Required steps done: the card shows only the optional ones until they're done too, or hidden.
  def extras_only? = complete?

  # Shown on the dashboard until it's finished (businesses.onboarded_at, stamped the first time
  # every step, optional ones too, is done) or this member hid it for themselves. A business
  # stamped before the optional steps existed stays finished: no card comes back for it.
  def visible? = business.onboarded_at.nil? && membership&.setup_hidden_at.nil? && !finish!
  def hidden_by_member? = business.onboarded_at.nil? && membership&.setup_hidden_at.present?

  # #482 (owner, 2026-12-01): the quote step opens Settings first when the business has neither a
  # phone nor an email, so clients would have no way to reach it. This checks the business's own
  # contact, not the location-first contact_reachable? that the send gate uses (#519): a first
  # quote has no location yet, and the business's contact is what every location falls back to,
  # so once it's set no send is blocked for want of a way to reach someone.
  def details? = business.phone.present? || business.email.present?

  # #621: with Quotes off, where each step's button goes: the newest job still to book, the newest
  # invoice still to send (or job to bill), the newest invoice still owed.
  def job_to_schedule = Job.where(status: "unscheduled").order(created_at: :desc).first
  def invoice_to_send = Invoice.where(status: "draft", sent_at: nil).order(updated_at: :desc).first
  def job_to_invoice = Job.order(created_at: :desc).first
  def invoice_to_pay = Invoice.where(status: Invoice::OUTSTANDING).order(sent_at: :desc).first

  def latest_draft = defined?(@latest_draft) ? @latest_draft : (@latest_draft = Quote.drafts.order(updated_at: :desc).first)

  # Starter services come without prices; the step is done when something has a price.
  def unpriced_services? = CatalogItem.active.exists? && !priced_services?

  # #483: the "Set your prices" page lists only services with no price at all, so the step links
  # there only while one exists; services priced at $0 are fixed in the Services list instead.
  def services_without_price? = CatalogItem.active.where(unit_price_cents: nil).exists?
  # The industry's starter services, offered in one action.
  def preset
    return @preset if defined?(@preset)

    @preset = (IndustryPreset.for(business.industry) if business.industry.present?)
  end

  private

  attr_reader :business, :membership

  # Remembers the first time every step is done, so the checklist stays gone even if a detail is
  # cleared later (and the dashboard stops checking).
  def finish!
    return false unless steps.all?(&:done)

    business.update_columns(onboarded_at: Time.current)
    true
  end

  # #289: the first quote sent; #621: with Quotes off, the work itself: a job, booked, invoiced
  # and paid (the first steps #618 continues with Quotes on).
  def first_work_steps
    if business.quotes_on?
      return [ Step.new(key: "quote", title: "Send your first quote", text: quote_text, done: business.first_quote_sent_at.present?, optional: false,
                        action: quote_action) ]
    end

    [
      Step.new(key: "job", title: "Create a job", text: "Pick the client and what you'll do.", done: Job.exists?, optional: false, action: "Create a job"),
      Step.new(key: "schedule", title: "Schedule it", text: "Book a visit: the day, the time, and who's going.", done: Visit.exists?, optional: false,
               action: "Schedule it"),
      Step.new(key: "invoice", title: "Send the invoice", text: "Bill the work by email or as a link.", done: Invoice.where.not(sent_at: nil).exists?,
               optional: false, action: "Send the invoice"),
      Step.new(key: "payment", title: "Record a payment", text: "Cash, check or card: mark what they paid.", done: Payment.exists?, optional: false,
               action: "Record a payment")
    ]
  end

  def priced_services? = CatalogItem.active.where("unit_price_cents > 0").exists?

  def services_action
    return "Set your prices" if CatalogItem.active.exists?

    preset ? "Add #{preset.item_list.size} starter services" : "Add services"
  end

  def quote_action
    return "Add your phone or email" unless details?

    latest_draft ? "Finish your quote" : "Create a quote"
  end

  def quote_text
    return "Add your phone number or business email first, so clients can reach you. Then pick the client and services, and send." unless details?

    "Pick the client, add services, send it by email or as a link."
  end

  # Without the platform's Stripe key (development, a fresh staging) online payments can't be set
  # up, so the step is left out rather than never finishing; a connected account still counts.
  def payments_available? = PaymentGateway.current.configured? || business.payment_account.present?

  PAYMENT_ACTIONS = { "onboarding_incomplete" => "Finish setting up", "restricted" => "Finish setting up",
                      "pending_verification" => "See where it's at" }.freeze
  def payments_action = PAYMENT_ACTIONS.fetch(business.payment_account&.status, "Set up payments")

  def payments_text
    return "Stripe is checking your details. Payments switch on when it's done." if business.payment_account&.status == "pending_verification"
    return "Stripe needs a few more details to turn payments on." if business.payment_account&.status.in?(%w[onboarding_incomplete restricted])

    "Clients pay by card, Apple Pay or Google Pay from the invoice, straight to your own Stripe account."
  end

  def requests_text
    return "Your request form is on. Share its link on your website, cards or van." if business.request_form_enabled?

    "Customers can ask for work from a page of your own. It's off until you turn it on."
  end

  def services_text
    return "A price of $0 doesn't count. Give at least one service a price above $0." if unpriced_services? && !services_without_price?
    return "Give at least one service a price. The rest can stay \"Price on quote\"." if unpriced_services?
    return "Start from the common services for your industry, then set your prices." unless preset

    "#{preset.item_list.first(3).map(&:name).join(", ")} and more, ready to price."
  end
end
