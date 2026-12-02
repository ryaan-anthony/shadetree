require "test_helper"
require "rake"

# #509: the step to run before rolling back past usual invoice terms.
class InvoicesTaskTest < ActiveSupport::TestCase
  setup do
    Rails.application.load_tasks unless Rake::Task.task_defined?("invoices:usual_terms_to_custom")
    @business = businesses(:one)
    @business.update!(plan_overrides: { "features" => { "automations" => true }, "limits" => { "active_automations" => nil } })
  end

  teardown { Current.reset }

  def run_task
    out = StringIO.new
    $stdout, old = out, $stdout
    Rake::Task["invoices:usual_terms_to_custom"].reenable
    Rake::Task["invoices:usual_terms_to_custom"].invoke
    out.string
  ensure
    $stdout = old
  end

  def rule(name, actions, enabled: true)
    Tenancy.with_business(@business) do
      AutomationRule.create!(name:, trigger: "job_completed", delay_minutes: 0, conditions: {}, actions:, enabled:)
    end
  end

  test "auto-invoice rules that keep a draft are switched off and listed; the others are left alone" do
    draft = rule("Invoice as a draft", [ { "type" => "notify_team", "team" => "office" }, { "type" => "invoice_job", "mode" => "draft" } ])
    send = rule("Invoice and send", [ { "type" => "invoice_job", "mode" => "send" } ])
    old = rule("Invoice it", [ { "type" => "invoice_job" } ])
    off = rule("Already off", [ { "type" => "invoice_job", "mode" => "draft" } ], enabled: false)

    out = run_task

    assert_match "Switched off: business #{@business.id} (#{@business.name}) | Invoice as a draft", out
    assert_match "1 automations that keep invoices as drafts are switched off", out
    assert_not_includes out, "Already off"
    Tenancy.with_business(@business) do
      assert_equal [ false, true, true, false ], [ draft, send, old, off ].map { _1.reload.enabled? }
    end
    assert_match "0 automations", run_task
  end
end
