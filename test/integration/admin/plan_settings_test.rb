require "test_helper"

# BIL-01: Settings → Plan, and the gates wired to plans: the team size on invitations, and the
# number of free businesses one person may own.
class Admin::PlanSettingsTest < ActionDispatch::IntegrationTest
  setup do
    @business = businesses(:one)
    @owner = users(:one)
    sign_in @owner
    post switch_admin_business_path, params: { business: @business.uid }
  end

  test "the plan page shows the plan, what's used and included, and the other plans; only for settings people" do
    get admin_plan_path
    assert_response :success
    assert_select "#current-plan", /You're on Free/
    assert_select "#limit-team_members", /1 of 2/
    assert_select "#limit-clients_served", /0 of 10/
    assert_select "#limit-storage_bytes", 0, "storage isn't metered yet (#625): only in Compare plans"
    assert_select "#compare-plans th", /Pro.*\$49\.00\/month/m
    assert_select "#compare-plans th", { text: /Starter/, count: 0 }, "retired (#615)"
    assert_select "#compare-plans tr", /Photos and attachments\s*1 GB\s*50 GB\s*150 GB/
    assert_select "#compare-plans tr#limit-documents", /Quotes, invoices and receipts \(PDFs\)\s*No limit\s*No limit\s*No limit/
    assert_select "#compare-plans th", /Free \(yours\)/
    assert_select "#compare-plans td", /Unlimited/
    assert_select "#current-plan [id^=feature-], #current-plan #plan-features", 0, "the features are in Compare plans, not repeated in the summary"
    assert_select "#current-plan #limit-clients_served #usage-resets", /resets on/
    assert_select "#compare-plans #feature-locations th", "Unlimited locations"

    @business.update!(plan: plans(:starter))
    get admin_plan_path
    assert_select "#compare-plans th", /Starter \(yours\)/, "a hidden plan the business is on still shows"
    sign_out :user
    assert_permission_matrix(owner: true, admin: true, technician: false) { get admin_plan_path }
  end

  test "your own column shows what Shadetree gave you on top of the plan; the other plans show their own" do
    @business.update!(plan_overrides: { "features" => { "locations" => true }, "limits" => { "team_members" => 7 } })
    get admin_plan_path
    free = css_select("#compare-plans thead th[scope=col]").map(&:text).index { _1.include?("Free (yours)") }
    pro = css_select("#compare-plans thead th[scope=col]").map(&:text).index { _1.include?("Pro") }
    cells = ->(row) { css_select("#compare-plans tr#{row} > *").map { _1.text.squish } }
    assert_equal "Included", cells.call("#feature-locations")[free], "the override shows in Free's own column"
    assert_equal "Not included", cells.call("#feature-locations")[pro]
    team_row = css_select("#compare-plans tbody tr").find { _1.at("th").text == "Team members" }
    assert_equal "7", team_row.css("> *")[free].text.squish
    assert_equal "5", team_row.css("> *")[pro].text.squish
    assert_select "#current-plan .figures #limit-team_members dd.figure", "1 of 7"
    assert_select "#current-plan .figures #limit-clients_served dd.figure-note#usage-resets", /resets on/
  end

  test "a comp's end date is shown as a date, not as markup" do
    @business.update_columns(comp_plan_id: plans(:starter).id, comp_ends_at: 30.days.from_now)
    Billing::PlanResolver.apply!(@business)
    get admin_plan_path
    assert_select "#comp-status", /Shadetree has given you Starter until/
    assert_select "#comp-status time[datetime]", 1
    assert_no_match "&lt;time", response.body
  end

  test "invitations stop at the plan's team size, counting pending ones" do
    post admin_invitations_path, params: { invitation: { email: "first@example.com", role: "technician" } }
    assert_match "Invitation sent", flash[:notice]
    post admin_invitations_path, params: { invitation: { email: "second@example.com", role: "technician" } }
    assert_match "Your Free plan includes 2 people, counting you and pending invitations. Revoke an invitation", flash[:alert]
    @business.update!(plan_overrides: { "limits" => { "team_members" => 5 } })
    post admin_invitations_path, params: { invitation: { email: "second@example.com", role: "technician" } }
    assert_match "Invitation sent", flash[:notice]
  end

  test "the Team page shows the places used, warns at one left, and at the limit offers plans or revoking (#499)" do
    @business.update!(plan_overrides: { "limits" => { "team_members" => 3 } })
    get admin_team_path
    assert_select "#team-places", "1 of 3 people on your plan."
    assert_select ".card-subtitle", "1 person"
    post admin_invitations_path, params: { invitation: { email: "first@example.com", role: "technician" } }
    get admin_team_path
    assert_select "#team-places", /2 of 3 people on your plan \(1 invited, not yet joined\)\. 1 place left\./
    assert_select ".card-subtitle", "1 person, 1 invited"
    assert_select "#team-limit", 0
    post admin_invitations_path, params: { invitation: { email: "second@example.com", role: "technician" } }
    get admin_team_path
    assert_select "#team-places", "3 of 3 people on your plan (2 invited, not yet joined)."
    assert_select "#team-places-left", 0
    assert_select "#team-limit", /includes 3 people, counting you and pending invitations\. Revoking an invitation that hasn't been accepted frees a place\./
    assert_select "a#team-limit-plans[href='#{admin_plan_path(anchor: "compare-plans")}']", "See bigger plans"

    sign_out :user
    admin = member_with_role(:admin)
    sign_in admin
    post switch_admin_business_path, params: { business: @business.uid }
    get admin_team_path
    assert_select "#team-limit", /Ask #{@owner.first_name} about a bigger plan\./
    assert_select "#team-limit-plans", 0
    @business.update!(plan_overrides: { "limits" => { "team_members" => nil } })
    get admin_team_path
    assert_select "#team-places", 0, "no count without a limit"
  end

  test "one person may own three businesses on the free plan" do
    2.times { |i| Business.create!(owner: @owner, name: "Shop #{i}", industry: "landscaping", timezone: "America/New_York") }
    post admin_business_path, params: { business: { name: "Fourth", industry: "landscaping", timezone: "America/New_York" } }
    assert_response :unprocessable_content
    assert_select "[role=alert]", /already own 3 businesses on the free plan/
    assert_raises(ActiveRecord::RecordInvalid) { Business.create!(owner: @owner, name: "Sneaky", industry: "landscaping", timezone: "America/New_York") }
    @owner.owned_businesses.where.not(id: @business.id).first.update!(plan: plans(:starter))
    post admin_business_path, params: { business: { name: "Fourth", industry: "landscaping", timezone: "America/New_York" } }
    assert_redirected_to edit_admin_workflow_path(from: "setup") # #621
  end

  test "usage shows on the plan page with the reset date, by the send action, and on the dashboard" do
    travel_to Time.utc(2026, 11, 18, 15) do
      get admin_plan_path
      assert_select "#usage-resets", /resets on Dec 1, 2026/
      quote = as_business(@business) do
        client = Client.create!(display_name: "Maria", contact_methods_attributes: [ { kind: "phone", value: "5550100100" } ])
        Quote.start(client:).tap { _1.sync_line_items([ { "key" => "a", "name" => "Work", "quantity" => "1", "unit_price" => "100" } ]) && _1.save! }
      end
      as_business(@business) { quote.mark_sent!(by: @owner, channel: "link") }
      draft = as_business(@business) { Quote.start(client: quote.client).tap { _1.sync_line_items([ { "key" => "a", "name" => "Work", "quantity" => "1", "unit_price" => "100" } ]) && _1.save! } }
      get edit_admin_quote_path(draft)
      assert_select "#client-usage", /Served 1 of your 10 free clients this month/ # #289: what the 10 is
      get new_admin_quote_send_path(draft)
      assert_select "#client-usage", /Served 1 of your 10 free clients this month/
      get admin_root_path
      assert_select "#clients-served-usage", "1"
      assert_select "#clients-served-allowance", /Of your 10 free clients this month · resets Dec 1, 2026/
      as_business(@business) { quote.reload.revise!(by: @owner) }
      get edit_admin_quote_path(quote)
      assert_select "#client-usage", 0, "a revision's send doesn't count"
      @business.update!(plan: plans(:business))
      get edit_admin_quote_path(draft)
      assert_select "#client-usage", 0, "no limit, no indicator"
    end
  end

  test "reactivating a member or resending an expired invitation can't go past the team size" do
    member = member_with_role("technician", business: @business)
    membership = as_business(@business) { BusinessUser.find_by!(user: member) }
    as_business(@business) { membership.update!(active: false, deactivated_at: Time.current) }
    expired = as_business(@business) { Invitation.create!(email: "late@example.com", role: "technician", invited_by: @owner).tap { _1.update_columns(expires_at: 1.day.ago) } }
    as_business(@business) { Invitation.create!(email: "now@example.com", role: "technician", invited_by: @owner) }
    patch reactivate_admin_member_path(membership)
    assert_match "includes 2 people", flash[:alert]
    assert_not as_business(@business) { membership.reload.active? }
    post resend_admin_invitation_path(expired)
    assert_match "includes 2 people", flash[:alert]
    assert as_business(@business) { expired.reload.expires_at.past? }
  end

  test "a paid plan hides Powered by Shadetree on client pages and emails" do
    quote = as_business(@business) do
      client = Client.create!(display_name: "Maria", contact_methods_attributes: [ { kind: "email", value: "maria@example.com" } ])
      Quote.start(client:).tap { _1.sync_line_items([ { "key" => "a", "name" => "Work", "quantity" => "1", "unit_price" => "100" } ]) && _1.save! && _1.update_column(:status, "sent") }
    end
    link = as_business(@business) { quote.client_link! }
    get client_link_path(link.token)
    assert_select "footer", /Powered by\s*Shadetree/
    @business.update!(plan: plans(:starter))
    get client_link_path(link.token)
    assert_select "footer", text: /Powered by/, count: 0
    assert_select "#report-page", "Sent using Shadetree. Report this page" # #580: whatever the plan
    mail = ClientMailer.with(business_id: @business.id, to: "maria@example.com", recipient_name: "Maria").test_message
    assert_match "Sent using", mail.html_part.body.to_s, "#580: every client email can be reported, whatever the plan"
    assert_match "Report this email", mail.html_part.body.to_s
    @business.update!(plan: plans(:free))
    mail = ClientMailer.with(business_id: @business.id, to: "maria@example.com", recipient_name: "Maria").test_message
    assert_match "Sent using Shadetree", mail.text_part.body.to_s
  end
end
