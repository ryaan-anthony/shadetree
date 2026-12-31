require "test_helper"

# NTF-07: Settings → Text messages, a client's yes on their page, and the request form's box.
class Admin::TextSettingsTest < ActionDispatch::IntegrationTest
  include AbuseProtectionTestHelper if defined?(AbuseProtectionTestHelper)

  setup do
    @business = businesses(:one)
    @client = texting_client(@business, agreed: false)
  end

  def settings(**given) = patch(admin_text_settings_path, params: { business: { text_hours_from: 480, text_hours_until: 1260, text_any_time: "0", **given } })

  test "nothing mentions texts until a plan on sale has them" do
    sign_in users(:one)
    get admin_message_templates_path
    assert_select "#settings-nav a", text: "Text messages", count: 0
    get admin_text_settings_path
    assert_response :not_found
    get settings_admin_notifications_path
    assert_no_match "Texts running out", response.body
    plans(:pro).update!(public: true, features: plans(:pro).features.merge("sms" => true))
    get admin_text_settings_path
    assert_select "#texts-upsell", /Part of the .* plan/
    assert_select "#settings-nav a", "Text messages"
    settings(text_any_time: "1")
    assert_not @business.reload.text_any_time
    get admin_client_path(@client)
    assert_select "#client-texts", 0
  end

  test "an owner chooses the kinds and the hours" do
    allow_texts!(@business, any_time: false)
    sign_in users(:one)
    get admin_text_settings_path
    assert_response :success
    assert_select "#text-allowance", /0\s+of 1,000 texts/
    assert_select "#text_kind_visit_reminder[checked]"
    assert_select "#text_kind_payment_receipt:not([checked])"
    settings(text_hours_from: 420, text_choices: { visit_reminder: "0", payment_receipt: "1" })
    assert_redirected_to admin_text_settings_path
    @business.reload
    assert_equal [ 420, false, true, true ], [ @business.text_hours_from, *%w[visit_reminder payment_receipt visit_booked].map { TextKind.fetch(_1).on?(@business) } ]
    settings(text_hours_from: 1260, text_hours_until: 480)
    assert_response :unprocessable_content
    settings(text_hours_from: 1260, text_hours_until: 480, text_any_time: "1")
    assert_redirected_to admin_text_settings_path
    settings(text_hours_from: 481)
    assert_response :unprocessable_content
  end

  test "technicians can't change them, or say a client agreed" do
    allow_texts!(@business)
    @business.business_users.find_or_create_by!(user: users(:two)) { _1.role = "technician" }.update!(role: "technician")
    sign_in users(:two)
    post switch_admin_business_path, params: { business: @business.uid }
    settings(text_any_time: "0")
    assert @business.reload.text_any_time
    post admin_client_text_consent_path(@client), params: { number: "2155550100", how: "phone" }
    as_business(@business) { assert_not TextConsent.exists? }
  end

  test "staff record a client's yes and how, and turn it off" do
    allow_texts!(@business)
    sign_in users(:one)
    get admin_client_path(@client)
    assert_select "#client-texts", /Not asked/
    post admin_client_text_consent_path(@client), params: { number: "2155550100", how: "in_person" }
    follow_redirect!
    assert_select "#client-texts", /Texts on.*In person/m
    delete admin_client_text_consent_path(@client)
    follow_redirect!
    assert_select "#client-texts", /Not asked/
    post admin_client_text_consent_path(@client), params: { number: "2155550100", how: "guessed" }
    as_business(@business) { assert_not TextConsent.active.exists? }
    TextOptOut.stop!("2155550100", keyword: "STOP")
    get admin_client_path(@client)
    assert_select "#client-texts", /They replied STOP/
    assert_select "#client-texts form", 0
  end

  test "another business's client isn't found" do
    allow_texts!(@business)
    other = texting_client(businesses(:two), agreed: false)
    sign_in users(:one)
    assert_not_found_across_businesses { post admin_client_text_consent_path(other), params: { number: "2155550100", how: "phone" } }
  end

  def ask(**fields)
    @business.update!(request_form_enabled: true)
    post public_request_path(@business.handle), params: { request_submission: { name: "Rosa", phone: "215-555-0140", address_line1: "1 Elm St", description: "Mow", **fields }, **form_guard_params("request:#{@business.handle}") }
  end

  def consents = as_business(@business) { TextConsent.active.includes(:client, service_request: :client).to_a }

  test "the request form asks, unticked, and keeps the words with a yes" do
    allow_texts!(@business)
    @business.update!(request_form_enabled: true)
    get public_request_path(@business.handle)
    assert_select "input[type=checkbox][name='request_submission[text_consent]']:not([checked])"
    ask(text_consent: "0")
    assert_empty consents
    ask(text_consent: "1", phone: "215-555-0141", name: "Lee")
    yes = consents.sole
    assert_equal [ "Lee", "2155550141", "request_form", TextConsent.form_wording(@business) ], [ yes.client.display_name, yes.number, yes.source, yes.wording ]
    assert_equal yes.client_id, yes.service_request.client_id
    ask(text_consent: "1", phone: "", email: "x@example.com")
    assert_response :unprocessable_content
  end

  test "for a client we had already, the form changes nothing: staff turn texts on from the request" do
    allow_texts!(@business)
    as_business(@business) do
      @client.contact_methods.create!(kind: "phone", value: "(215) 555-0102")
      TextConsent.give!(@client, number: "2155550100", source: "staff", how: "phone", wording: "Yes")
    end
    ask(text_consent: "1", phone: "215-555-0102") # anyone can know a phone number
    assert_equal [ "2155550100" ], consents.map(&:number)

    request = as_business(@business) { ServiceRequest.last }
    sign_in users(:one)
    get admin_service_request_path(request)
    assert_select "#request-texts", /Asked for texts/
    post admin_client_text_consent_path(@client, request:)
    yes = consents.sole
    assert_equal [ "2155550102", "On your request form", TextConsent.form_wording(@business), users(:one) ], [ yes.number, yes.given_label, yes.wording, yes.recorded_by ]
    get admin_service_request_path(request)
    assert_select "#request-texts", /and gets them/
    assert_select "#request-texts form", 0
    assert_in_delta request.created_at, yes.given_at, 1
    delete admin_client_text_consent_path(@client)
    get admin_service_request_path(request)
    assert_select "#request-texts form", 0, "turned off since"
  end

  test "a number that isn't on the client yet is said so, and can't be turned on" do
    allow_texts!(@business)
    as_business(@business) { @client.contact_methods.create!(kind: "email", value: "maria@example.com") }
    ask(text_consent: "1", email: "maria@example.com", phone: "215-555-0199")
    assert_empty consents
    request = as_business(@business) { ServiceRequest.last }
    sign_in users(:one)
    get admin_service_request_path(request)
    assert_select "#request-texts", /Add this number to/
    post admin_client_text_consent_path(@client, request:)
    assert_empty consents
  end

  test "the plan page says how many texts are used, and never calls 1,000 unlimited" do
    allow_texts!(@business)
    plans(:business).update!(public: true, features: plans(:business).features.merge("sms" => true))
    sign_in users(:one)
    get admin_plan_path
    assert_select "#plan-texts", /0 of 1,000 texts/
    assert_no_match(/Unlimited<\/strong> texts/, response.body)
  end

  test "the form doesn't ask for a business without texts" do
    @business.update!(request_form_enabled: true)
    get public_request_path(@business.handle)
    assert_select "input[name='request_submission[text_consent]']", 0
    ask(text_consent: "1")
    assert_empty consents
  end
end
