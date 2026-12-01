require "application_system_test_case"

# NTF-04, #501: the automation form starts on no trigger, shows the hints for the chosen one, and
# picks up a template added in another tab without losing what was typed.
class AutomationFormSystemTest < ApplicationSystemTestCase
  setup do
    @business = businesses(:one)
    @business.update!(plan_overrides: { "features" => { "automations" => true, "message_templates" => true } })
    visit new_user_session_path
    sign_in_with_form(users(:one).email)
    assert_text "Home"
  end

  test "choosing a trigger shows its hints, and a template added meanwhile can be chosen" do
    visit new_admin_automation_path
    assert_select "When", selected: "When should this run?"
    assert_text "Choose when it should run first.", count: 2
    assert_no_field "Email the client a template"

    select "A request comes in", from: "When"
    assert_no_text "Choose when it should run first."
    assert_text "Only clients who already have the tag"
    select "A visit is booked", from: "When"
    assert_no_text "Only clients who already have the tag"
    assert_text "To remind clients the day before a visit"

    fill_in "Name", with: "Day-after thanks"
    check "Email the client a template"
    assert_text "You don't have any templates yet."
    template = as_business(@business) { MessageTemplate.create!(name: "Thanks for having us", subject: "Thanks", body: "Hi {{client_first_name}}") }
    page.execute_script("document.dispatchEvent(new Event('visibilitychange'))") # back from the other tab
    select "Thanks for having us", from: "Template to email"
    assert_field "Name", with: "Day-after thanks"
    click_on "Turn on automation"

    assert_text "“Day-after thanks” is on."
    rule = as_business(@business) { AutomationRule.sole }
    assert_equal [ "visit_scheduled", [ { "type" => "send_template", "template" => template.uid } ] ], [ rule.trigger, rule.actions ]
  end
end
