require "test_helper"

# #616: the trial-ending and moved-to-Free emails say what changes on Free, from the plans' own
# limits and features, with the business's own numbers.
class BillingMailerTest < ActionMailer::TestCase
  setup do
    @business = businesses(:one)
    travel_to Time.utc(2026, 11, 10, 15)
    ENV["PLATFORM_POSTAL_ADDRESS"] = "1 Example Way, Austin, TX 78701"
  end

  teardown { ENV.delete("PLATFORM_POSTAL_ADDRESS") }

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

  test "the moved-to-Free email lists the plan's changes and what was done to fit it, once each (#616 with #622)" do
    @business.update_columns(plan_id: plans(:free).id, billing_status: "free")
    done = PlanDowngrade::Changes.none(from_plan: "Pro", to_plan: "Free").to_h
                                 .merge("automations_paused" => [ "Quote follow-up" ], "automation_limit" => 0, "features_lost" => [ "automations" ])
    mail = BillingMailer.with(business: @business.reload, user: users(:one), from_plan: "Pro", from_plan_key: "pro", reason: "trial_ended", changes: done).moved_to_free
    [ mail.text_part.body.to_s, mail.html_part.body.to_s ].each do |body|
      assert_match "What changed:", body
      assert_match "Automations", body
      assert_match "Quote follow-up", body
      assert_no_match "Turned off", body # the plan's own list says what's off
      assert_no_match "hadn't turned any on", body # the automations' own section says they were paused (#636 review)
      assert_no_match "Automations are off", body
      assert_match "“Powered by Shadetree” is back", body # features the sections don't cover stay in the list
      assert_equal 1, body.scan("Nothing has been deleted").size
      assert_match "switches paused automations back on when they all fit", body
    end
  end

  test "after an unpaid renewal, the email says to update the card, not that there's nothing to pay (#637 review)" do
    @business.update_columns(plan_id: plans(:free).id, billing_status: "past_due")
    mail = BillingMailer.with(business: @business, user: users(:one), from_plan: "Pro", from_plan_key: "pro", reason: "unpaid").moved_to_free
    text = mail.text_part.body.to_s
    assert_match "Update your card and your plan comes back as soon as a payment goes through.", text
    assert_match(%r{Update payment: \S+/admin/plan/billing\b}, text)
    assert_no_match(/nothing to pay|Choose a plan/, text)
    assert_match "/admin/plan/billing\" style=\"color:#047857;font-weight:600;\">Update payment</a>", mail.html_part.body.to_s
  end

  test "a moved-to-Free email queued before #616 still says it generally" do
    mail = BillingMailer.with(business: @business, user: users(:one), from_plan: "Pro", reason: "unpaid").moved_to_free
    text = mail.text_part.body.to_s
    assert_match "Nothing has been deleted", text
    assert_no_match "What changed:", text
  end

  # #617 ----------------------------------------------------------------------------------------

  def trialing! = @business.update_columns(trial_plan_id: plans(:pro).id, plan_id: plans(:pro).id, trial_ends_at: 3.days.from_now, billing_status: "trialing")

  def serve_a_client(kind = "quote_sent") = as_business do
    client = Client.create!(display_name: "Dana", contact_methods_attributes: [ { kind: "phone", value: "5125550100" } ])
    UsageEvent.record!(kind, client, client:)
  end

  test "the 3-day email offers 7 more days once a client is served; Keep Pro picks Pro and the monthly cycle" do
    trialing!
    text = BillingMailer.with(business: @business, user: users(:one), days_left: 3).trial_ending.text_part.body.to_s
    assert_no_match "Need more time?", text # no client served yet
    assert_match "/admin/plan?business=#{@business.uid}&interval=monthly&keep=pro#choose-plan", text
    assert_match "See plans: http://example.com/admin/plan?business=#{@business.uid}#choose-plan", text

    serve_a_client
    mail = BillingMailer.with(business: @business, user: users(:one), days_left: 3).trial_ending
    assert_match "Need more time? You can add 7 days to your trial, once: http://", mail.text_part.body.to_s
    assert_match "/admin/plan/extend-trial?business=#{@business.uid}", mail.html_part.body.to_s
    assert_no_match "Need more time?", BillingMailer.with(business: @business, user: users(:one), days_left: 1).trial_ending.text_part.body.to_s
    assert_nil mail.header["List-Unsubscribe"] # about the account: no "Stop these tips"

    @business.update_columns(trial_extended_at: 1.day.ago)
    assert_no_match "Need more time?", BillingMailer.with(business: @business, user: users(:one), days_left: 3).trial_ending.text_part.body.to_s
  end

  test "day 1's tip lists the setup steps, links the checklist and can be stopped in one click" do
    trialing!
    mail = BillingMailer.with(business: @business, user: users(:one)).trial_first_steps
    assert_equal "Send your first quote in 5 minutes · Test Business One", mail.subject
    text = mail.text_part.body.to_s
    assert_match "1. Add your services and prices", text
    assert_match "3. Send your first quote", text
    assert_match "Open your checklist: http://example.com/admin?business=#{@business.uid}", text
    assert_match "Stop these tips: http://example.com/tips/email?token=", text
    token = text[/tips\/email\?token=(\S+)/, 1]
    assert_equal users(:one), User.find_by_trial_tips_token(CGI.unescape(token))
    assert_equal "<#{text[/Stop these tips: (\S+)/, 1]}>", mail.header["List-Unsubscribe"].value
    assert_equal "List-Unsubscribe=One-Click", mail.header["List-Unsubscribe-Post"].value
    assert_match "Stop these tips</a>", mail.html_part.body.to_s
    assert_match "Shadetree · 1 Example Way, Austin, TX 78701", text # the postal address marketing email needs
    assert_no_match "(done)", text

    @business.update_columns(quotes_enabled: false)
    mail = BillingMailer.with(business: @business, user: users(:one)).trial_first_steps
    assert_equal "Book your first job in 5 minutes · Test Business One", mail.subject
    assert_match "Create a job", mail.text_part.body.to_s

    as_business { Client.create!(display_name: "Dana", contact_methods_attributes: [ { kind: "phone", value: "5125550100" } ]) }
    text = BillingMailer.with(business: @business, user: users(:one)).trial_first_steps.text_part.body.to_s
    assert_no_match "Add a client", text, "only the steps still to do"
    assert_match "1. Add your services and prices", text
  end

  test "no tip without the platform's postal address" do
    trialing!
    ENV.delete("PLATFORM_POSTAL_ADDRESS")
    assert_nil BillingMailer.with(business: @business, user: users(:one)).trial_first_steps.message.to
    assert_nil BillingMailer.with(business: @business, user: users(:one)).trial_midway.message.to
  end

  test "a tip queued before a client was served, the Owner stopped tips or the business subscribed isn't sent" do
    trialing!
    users(:one).update!(trial_tips_off: true)
    assert_nil BillingMailer.with(business: @business, user: users(:one)).trial_first_steps.message.to
    assert_nil BillingMailer.with(business: @business, user: users(:one)).trial_midway.message.to
    users(:one).update!(trial_tips_off: false)
    serve_a_client
    assert_nil BillingMailer.with(business: @business, user: users(:one)).trial_first_steps.message.to
    @business.update_columns(billing_status: "active")
    assert_nil BillingMailer.with(business: @business, user: users(:one)).trial_midway.message.to
  end

  test "the mid-trial tip says what's done so far, following the workflow, and one feature not tried yet" do
    trialing!
    mail = BillingMailer.with(business: @business, user: users(:one)).trial_midway
    assert_equal "Your Pro trial so far, and one thing to try · Test Business One", mail.subject
    text = mail.text_part.body.to_s
    assert_match "there's still time to try it on real work", text # nothing done yet
    assert_match "Let Shadetree follow up for you", text
    assert_match "Try automations: http://example.com/admin/automations?business=#{@business.uid}", text
    assert_match "Stop these tips: ", text

    serve_a_client
    serve_a_client("invoice_sent")
    as_business { AutomationRule.create!(name: "Thanks", trigger: "payment_received", delay_minutes: 0, conditions: {}, actions: [ { "type" => "notify_team", "team" => "office" } ], enabled: false) }
    text = BillingMailer.with(business: @business, user: users(:one)).trial_midway.text_part.body.to_s
    assert_match "- 1 quote sent\n- 0 quotes approved\n- 0 jobs\n- 1 invoice sent\n- 0 payments recorded", text
    assert_match "Make the emails sound like you", text # automations tried: the next one

    @business.update_columns(quotes_enabled: false)
    text = BillingMailer.with(business: @business, user: users(:one)).trial_midway.text_part.body.to_s
    assert_no_match(/quote/i, text.split("Make the emails").first) # #621: no quote figures with Quotes off
    assert_match "- 1 invoice sent", text
  end

  test "the mid-trial tip suggests only what the trial's plan has and Free lacks, last of all the branding" do
    trialing!
    as_business do
      AutomationRule.create!(name: "Thanks", trigger: "payment_received", delay_minutes: 0, conditions: {}, actions: [ { "type" => "notify_team", "team" => "office" } ], enabled: false)
      MessageTemplate.create!(name: "Follow-up", subject: "Hi", body: "Hello")
      Role.create!(name: "Office", permissions: %w[schedule])
    end
    text = BillingMailer.with(business: @business, user: users(:one)).trial_midway.text_part.body.to_s
    assert_match "Your brand, not ours", text
    assert_match "/admin/business/edit?business=#{@business.uid}&tab=branding", text

    @business.update_columns(trial_plan_id: plans(:free).id)
    assert_no_match "Your brand, not ours", BillingMailer.with(business: @business, user: users(:one)).trial_midway.text_part.body.to_s
  end
end


# #617: the development previews at /rails/mailers render, with nothing saved.
class BillingMailerPreviewTest < ActionMailer::TestCase
  setup { ENV["PLATFORM_POSTAL_ADDRESS"] = "1 Example Way, Austin, TX 78701" }
  teardown { ENV.delete("PLATFORM_POSTAL_ADDRESS") }

  test "each billing preview renders" do
    require Rails.root.join("test/mailers/previews/billing_mailer_preview")
    %i[trial_first_steps trial_midway trial_ending_3_days trial_ending_1_day moved_to_free].each do |email|
      mail = BillingMailerPreview.call(email)
      assert mail.subject.present?, email
    end
    assert_not_equal "trialing", Business.order(:id).first.reload.billing_status
  end
end
