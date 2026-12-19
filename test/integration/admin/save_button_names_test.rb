require "test_helper"

# PLT-25 (owner, 2026-12-19): each save button names what it saves.
class Admin::SaveButtonNamesTest < ActionDispatch::IntegrationTest
  setup do
    @business = businesses(:one)
    @business.update!(plan_overrides: { "features" => { "message_templates" => true } })
    sign_in users(:one)
    post switch_admin_business_path, params: { business: @business.uid }
  end

  test "the Business, Documents and Request form tabs, and the email templates" do
    { "business" => "Save business details", "documents" => "Save documents", "request_form" => "Save request form" }.each do |tab, label|
      get edit_admin_business_path(tab:)
      assert_select "input[type=submit][value=?]", label, 1, tab
      assert_select "input[type=submit][value='Save changes']", 0, tab
    end

    get edit_admin_message_template_path("quote_sent")
    assert_select "input[type=submit][value=?]", "Save email template"
    template = as_business(@business) { MessageTemplate.create!(name: "Fall offer", subject: "Fall", body: "Hi") }
    get edit_admin_custom_message_template_path(template)
    assert_select "input[type=submit][value=?]", "Save template"
  end
end
