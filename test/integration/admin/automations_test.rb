require "test_helper"

# NTF-04 part 2: Settings → Automations: recipes, building and editing rules, switching them on
# and off, the activity list, runs on each record, the plan gate, permissions and tenancy.
class Admin::AutomationsTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    @business = businesses(:one)
    @owner = users(:one)
    @business.update!(plan_overrides: { "features" => { "automations" => true, "message_templates" => true }, "limits" => { "active_automations" => 3 } })
    @template = as_business(@business) { MessageTemplate.create!(name: "Check-in", subject: "About {{document_number}}", body: "Hi {{client_first_name}}") }
    sign_in @owner
    post switch_admin_business_path, params: { business: @business.uid }
  end

  def rule_params(**overrides)
    { name: "Chase quotes", trigger: "quote_sent", delay_amount: "2", delay_unit: "days",
      conditions: { still_open: "1", total_at_least: "", client_tag: "" },
      actions: { send_template: { on: "1", template: @template.uid }, notify_team: { on: "1", team: "schedule" }, tag_client: { tag: "ignored" } } }.merge(overrides)
  end

  def rules = as_business(@business) { AutomationRule.order(:id).to_a }

  test "a ready-made automation turns on in one step, bringing its template; pressing again goes to it" do
    get admin_automations_path
    assert_select "#recipe-quote_follow_up button", "Turn on"
    assert_difference -> { as_business(@business) { MessageTemplate.custom.count } } do
      post recipe_admin_automations_path(key: "quote_follow_up")
    end
    rule = rules.last
    assert_redirected_to admin_automations_path
    assert_equal [ "quote_sent", 3 * 24 * 60, "quote_follow_up" ], [ rule.trigger, rule.delay_minutes, rule.recipe ]
    follow_redirect!
    assert_select "#automation-#{rule.uid}", /3 days after a quote is sent, if it's still open: email “Quote follow-up”\./
    assert_select "#recipe-quote_follow_up a[href=?] [data-status='automation:on']", edit_admin_automation_path(rule), "On"
    as_business(@business) { rule.update!(enabled: false) }
    get admin_automations_path
    assert_select "#recipe-quote_follow_up a[href=?][aria-label=?] [data-status='automation:off']", edit_admin_automation_path(rule), "Quote follow-up is off: open it", "Off"
    post recipe_admin_automations_path(key: "quote_follow_up")
    assert_redirected_to edit_admin_automation_path(rule)
    assert_equal 1, rules.size
    post recipe_admin_automations_path(key: "nope")
    assert_response :not_found
  end

  test "build an automation from the form, edit it, switch it off and on, and delete it" do
    get new_admin_automation_path
    assert_select "select[name='automation_rule[trigger]'] option[data-subject=Quote]"
    assert_select "select[name='automation_rule[trigger]'][required] option[selected][disabled][value='']", "When should this run?" # #501
    assert_select "select[name='automation_rule[trigger]'] option[selected]", 1
    post admin_automations_path, params: { automation_rule: rule_params(trigger: "") }
    assert_response :unprocessable_content
    assert_select "[role=alert]", "Choose when it should run."
    post admin_automations_path, params: { automation_rule: rule_params(trigger: "", name: "") }
    assert_select "[role=alert] li", [ "Name can't be blank.", "Choose when it should run." ].then { |items| { count: 2, text: Regexp.union(items) } }
    assert_select "[role=alert] li:last-child", "Choose when it should run."
    post admin_automations_path, params: { automation_rule: rule_params }
    assert_redirected_to admin_automations_path
    rule = rules.last
    assert_equal 2 * 24 * 60, rule.delay_minutes
    assert_equal({ "still_open" => "1" }, rule.conditions, "empty fields aren't conditions")
    assert_equal [ { "type" => "send_template", "template" => @template.uid }, { "type" => "notify_team", "team" => "schedule" } ], rule.actions,
                 "only ticked steps are kept"

    get edit_admin_automation_path(rule)
    assert_select "input[name='automation_rule[delay_amount]'][value='2']"
    assert_select "select[name='automation_rule[delay_unit]'] option[selected]", "days"
    patch admin_automation_path(rule), params: { automation_rule: rule_params(delay_amount: "6", delay_unit: "hours", conditions: { total_at_least: "500" }) }
    assert_equal [ 360, { "total_at_least" => "500" } ], [ rule.reload.delay_minutes, rule.conditions ]

    patch toggle_admin_automation_path(rule)
    assert_not rule.reload.enabled?
    patch toggle_admin_automation_path(rule)
    assert rule.reload.enabled?
    delete admin_automation_path(rule)
    assert_empty rules
  end

  test "steps and conditions that don't fit the trigger are refused, with the reason" do
    post admin_automations_path, params: { automation_rule: rule_params(actions: { invoice_job: { on: "1" } }) }
    assert_response :unprocessable_content
    assert_select "[role=alert]", /doesn't fit/
    post admin_automations_path, params: { automation_rule: rule_params(trigger: "request_received", conditions: { paid_in_full: "1" }) }
    assert_response :unprocessable_content
    assert_select "[role=alert]", /paid in full.*doesn't fit/
    post admin_automations_path, params: { automation_rule: rule_params(actions: {}) }
    assert_select "[role=alert]", /need at least one/
    # #501: N2-49, an email step with no template chosen (or none saved yet)
    post admin_automations_path, params: { automation_rule: rule_params(actions: { send_template: { on: "1" } }) }
    assert_select "[role=alert]", "Choose a template, or add one first."
    assert_select "a[href=?][target=_blank]", new_admin_custom_message_template_path, "New template"
    assert_select "turbo-frame#automation-templates[data-reload-url=?]", new_admin_automation_path
  end

  test "#501: hints for a request's tag condition and a visit's wait" do
    get new_admin_automation_path(trigger: "request_received")
    assert_select "[data-triggers=request_received]:not([hidden])", /Only clients who already have the tag/
    assert_select "[data-triggers=visit_scheduled][hidden] a[href=?]", admin_message_templates_path
    get new_admin_automation_path(trigger: "visit_scheduled")
    assert_select "[data-triggers=visit_scheduled]:not([hidden])", /To remind clients the day before a visit, use “Reminder the day before” in\s+Messages/
    assert_select "[data-triggers='']:not([hidden])", false
  end

  test "unconfirmed senders can't set up automations; odd values and a deleted template are handled" do
    @owner.update_columns(confirmed_at: nil)
    # #516: said before anything is typed, with the buttons that turn one on waiting
    get admin_automations_path
    assert_select "#confirm-to-automate", /confirm your email address before turning one on/
    assert_select "#recipe-quote_follow_up button[disabled]", "Turn on"
    get new_admin_automation_path
    assert_select "#confirm-to-automate", /confirm your email address before saving one/
    assert_select "input[type=submit][value='Turn on automation'][disabled]"
    post recipe_admin_automations_path(key: "quote_follow_up")
    assert_match "Confirm your email", flash[:alert]
    assert_empty rules
    @owner.update_columns(confirmed_at: Time.current)
    post admin_automations_path, params: { automation_rule: rule_params(conditions: { client_tag: %w[a b] }, actions: { tag_client: { on: "1", tag: %w[x y] } }) }
    assert_response :unprocessable_content, "array values aren't kept, so the tag step has no tag"
    post admin_automations_path, params: { automation_rule: rule_params(delay_amount: "91", delay_unit: "days") }
    assert_select "[role=alert]", /can be up to 90 days/
    post admin_automations_path, params: { automation_rule: rule_params }
    rule = rules.last
    as_business(@business) { @template.destroy! }
    get edit_admin_automation_path(rule)
    assert_select "option[selected]", /deleted template/
    patch toggle_admin_automation_path(rule)
    assert_not rule.reload.enabled?, "a rule whose template was deleted can still be turned off"
  end

  test "the plan's limit on active automations: turning one on past it says so" do
    3.times { |i| post admin_automations_path, params: { automation_rule: rule_params(name: "Rule #{i}") } }
    as_business(@business) { AutomationRule.last.update!(enabled: false) }
    post admin_automations_path, params: { automation_rule: rule_params(name: "Fourth") }
    post admin_automations_path, params: { automation_rule: rule_params(name: "Fifth") }
    assert_select "[role=alert]", "Your plan includes 3 active automations. Switch one off, or see plans for more." # #501: one full stop
    off = rules.find { !_1.enabled? }
    patch toggle_admin_automation_path(off)
    assert_not off.reload.enabled?
    assert_match "includes 3 active automations", flash[:alert]
  end

  test "activity is listed on the page and on the record, without client names" do
    quote = as_business(@business) do
      maria = Client.create!(display_name: "Maria Lopez", contact_methods_attributes: [ { kind: "email", value: "maria@example.com" } ])
      AutomationRule.create!(name: "Tell the office", trigger: "quote_sent", actions: [ { "type" => "notify_team", "team" => "office" } ])
      Quote.start(client: maria).tap do
        _1.sync_line_items([ { "key" => "a", "name" => "Cleanup", "quantity" => "1", "unit_price" => "200", "taxable" => "0" } ])
        _1.save!
      end
    end
    perform_enqueued_jobs(only: AutomationRunJob) { as_business(@business) { quote.mark_sent!(by: @owner, channel: "link") } }
    get admin_automations_path
    assert_select "[id^=automation-run-]", /Tell the office for #{quote.number}.*Notified 1 person.*Done/m
    get admin_quote_path(quote)
    assert_select "#automation-runs", /Tell the office.*Notified 1 person/m
  end

  test "on a paid plan without automations, the banner names the plan that has them (#289)" do
    Plan.create!(key: "pro", name: "Pro", public: true, position: 5, monthly_price_cents: 4900, annual_price_cents: 49_000, limits: {}, features: { "automations" => true })
    @business.update!(plan: plans(:starter), plan_overrides: {})
    get admin_automations_path
    assert_select ".banner", /View only on Starter\. Automations come with Pro and up\./
  end

  test "without the plan feature the page explains, history stays, and nothing can be changed" do
    rule = as_business(@business) { AutomationRule.create!(name: "Kept", trigger: "quote_sent", actions: [ { "type" => "notify_team", "team" => "office" } ]) }
    @business.update!(plan_overrides: {})
    get admin_automations_path
    assert_select ".banner", /View only on Free\. Automations come with a bigger plan.*paused/m
    assert_select "#automation-#{rule.uid}", /Kept/
    assert_select "#recipe-quote_follow_up", count: 0
    get new_admin_automation_path
    assert_redirected_to admin_automations_path
    patch toggle_admin_automation_path(rule)
    assert rule.reload.enabled?
  end

  test "only people who manage settings see automations, and another business's are not found" do
    theirs = as_business(businesses(:two)) do
      AutomationRule.create!(name: "Theirs", trigger: "quote_sent", actions: [ { "type" => "notify_team", "team" => "office" } ])
    end
    assert_not_found_across_businesses { get edit_admin_automation_path(theirs) }
    assert_not_found_across_businesses { patch toggle_admin_automation_path(theirs) }
    assert_not_found_across_businesses { delete admin_automation_path(theirs) }
    post switch_admin_business_path, params: { business: businesses(:two).uid } # user one is a technician there
    get admin_automations_path
    assert_response :forbidden
  end

  test "#509: invoice the job can keep the invoice as a draft to check instead of emailing it (owner, 2026-12-01)" do
    post admin_automations_path, params: { automation_rule: rule_params(name: "Invoice it", trigger: "job_completed", delay_amount: "0", conditions: {},
                                                                         actions: { invoice_job: { on: "1", mode: "draft" } }) }
    rule = rules.last
    assert_equal [ { "type" => "invoice_job", "mode" => "draft" } ], rule.actions
    get admin_automations_path
    assert_select "li", /create the invoice as a draft to check/
    get edit_admin_automation_path(rule)
    assert_select "select[name='automation_rule[actions][invoice_job][mode]'] option[selected]", "Keep it as a draft for me to check"
    patch admin_automation_path(rule), params: { automation_rule: rule_params(name: "Invoice it", trigger: "job_completed", delay_amount: "0", conditions: {},
                                                                               actions: { invoice_job: { on: "1", mode: "later" } }) }
    assert_response :unprocessable_content
    assert_select "[role=alert]", /need a choice of what happens to the invoice/

    # the draft it makes is pointed out on the job, so it isn't missed
    job, draft = as_business(@business) do
      client = Client.create!(display_name: "Maria Lopez", contact_methods_attributes: [ { kind: "phone", value: "5550100100" } ])
      job = Job.create!(client:, title: "Fence", line_items_attributes: [ { name: "Fence", quantity: 1, unit_price: 400 } ])
      job.complete!(by: @owner)
      [ job, Invoice.from_job!(job.reload) ]
    end
    get admin_job_path(job)
    assert_select ".banner-success #job-draft-#{draft.uid}", /#{draft.number} is a draft: check it and send it\./
    assert_select "#job-draft-#{draft.uid} a[href=?]", edit_admin_invoice_path(draft)
    as_business(@business) { draft.update_columns(created_by_id: @owner.id) }
    get admin_job_path(job)
    assert_select "#job-draft-#{draft.uid}", 0, "one made by hand opened in the builder already"
  end
end
