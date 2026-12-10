require "test_helper"

# #616: the trial-ending and moved-to-Free emails say what changes on Free, from the plans' own
# limits and features, with the business's own numbers.
class BillingMailerTest < ActionMailer::TestCase
  setup do
    @business = businesses(:one)
    travel_to Time.utc(2026, 11, 10, 15)
  end

  def as_business(&) = Tenancy.with_business(@business, &)

  test "the trial-ending email lists what changes on Free, with this business's numbers, Keep and See plans" do
    @business.update_columns(trial_plan_id: plans(:pro).id, plan_id: plans(:pro).id, trial_ends_at: 3.days.from_now, billing_status: "trialing")
    as_business { Invitation.create!(email: "crew@example.com", role: "technician", invited_by: users(:one)) }

    mail = BillingMailer.with(business: @business, user: users(:one), days_left: 3).trial_ending
    assert_equal "Your Pro trial for Test Business One ends on Nov 13", mail.subject, "the date, not a countdown"
    text = mail.text_part.body.to_s
    assert_match "If you don't choose a plan, you move to Free that day by itself, with nothing to pay.", text
    assert_match "- Clients served a month: unlimited on Pro, 10 on Free. You've served 0 this month.", text
    assert_match "- Team members: 5 on Pro, 2 on Free. You have 2, counting you and pending invitations. There'd be no room to invite more.", text
    assert_match "- Photos and attachments: 50 GB on Pro, 1 GB on Free. You haven't added any yet.", text
    assert_match "- Automations turn off.", text
    assert_match "- “Powered by Shadetree” returns on your client pages and emails.", text
    assert_match "- Nothing is deleted", text
    assert_match "Keep Pro: http://", text
    assert_no_match(/read-only|hurry|last chance/i, text)
    html = mail.html_part.body.to_s
    assert_match "<li style=\"margin:0 0 6px;\">Custom roles turn off.", html
    assert_match "#choose-plan\" style=\"color:#047857;font-weight:600;\">Keep Pro</a>", html
  end

  test "active automations are counted, once, with automations turning off" do
    @business.update_columns(trial_plan_id: plans(:pro).id, plan_id: plans(:pro).id, trial_ends_at: 3.days.from_now, billing_status: "trialing")
    2.times { |i| as_business { AutomationRule.create!(name: "Rule #{i}", trigger: "quote_approved", delay_minutes: 0, conditions: {}, actions: [ { "type" => "notify_team", "team" => "office" } ], enabled: true) } }
    text = BillingMailer.with(business: @business, user: users(:one), days_left: 3).trial_ending.text_part.body.to_s
    assert_match "- Automations turn off: your 2 active automations would stop running until you choose a plan with them. Nothing that comes due meanwhile is sent later.", text
    assert_no_match "Active automations", text
  end

  test "a plan with nothing more than Free lists nothing, and still says the date" do
    @business.update_columns(trial_plan_id: plans(:free).id, trial_ends_at: 1.day.from_now, billing_status: "trialing")
    text = BillingMailer.with(business: @business, user: users(:one), days_left: 1).trial_ending.text_part.body.to_s
    assert_match "ends on November 11, 2026", text
    assert_no_match "Here's what changes", text
  end

  test "the moved-to-Free email says what changed, against the plan it left" do
    @business.update_columns(plan_id: plans(:free).id, billing_status: "free")
    Business.where(id: @business.id).update_all(storage_bytes_used: 2.gigabytes)
    mail = BillingMailer.with(business: @business.reload, user: users(:one), from_plan: "Pro", from_plan_key: "pro", reason: "trial_ended").moved_to_free
    assert_equal "Test Business One is now on Free", mail.subject
    text = mail.text_part.body.to_s
    assert_match "moved from Pro to Free because the trial ended.", text
    assert_match "What changed:", text
    assert_match "- Clients served a month: 10 on Free, down from unlimited on Pro. You've served 0 this month.", text
    assert_match "- Photos and attachments: 1 GB on Free, down from 50 GB on Pro. You use 2 GB. New ones can't be added until there's room for them.", text
    assert_match "- Automations are off. You hadn't turned any on.", text
    assert_match "- “Powered by Shadetree” is back on your client pages and emails.", text
    assert_match "- Nothing has been deleted", text
    assert_no_match(/would|read-only/, text)
  end

  test "after an unpaid renewal, the email says to update the card, not that there's nothing to pay (#637 review)" do
    @business.update_columns(plan_id: plans(:free).id, billing_status: "past_due")
    mail = BillingMailer.with(business: @business, user: users(:one), from_plan: "Pro", from_plan_key: "pro", reason: "unpaid").moved_to_free
    text = mail.text_part.body.to_s
    assert_match "Update your card and your plan comes back as soon as a payment goes through.", text
    assert_match(/Update payment: \S+#billing/, text)
    assert_no_match(/nothing to pay|Choose a plan/, text)
    assert_match "#billing\" style=\"color:#047857;font-weight:600;\">Update payment</a>", mail.html_part.body.to_s
  end

  test "a moved-to-Free email queued before #616 still says it generally" do
    mail = BillingMailer.with(business: @business, user: users(:one), from_plan: "Pro", reason: "unpaid").moved_to_free
    text = mail.text_part.body.to_s
    assert_match "Nothing has been deleted", text
    assert_no_match "What changed:", text
  end
end
