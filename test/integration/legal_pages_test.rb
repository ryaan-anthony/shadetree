require "test_helper"

# MKT-03: the legal and trust pages, their versions, acceptance at sign-up and re-acceptance.
class LegalPagesTest < ActionDispatch::IntegrationTest
  include ClientLinkDocumentHelpers

  # A material update to the Terms, in force from 2027-01-01.
  def with_material_terms_update
    original = LegalDocument::ALL
    updated = original.merge("terms" => LegalDocument.new("terms", "Terms of Service", "x", [
      LegalDocument::FIRST, { version: "2027-01-01", effective_on: Date.new(2027, 1, 1), summary: "New billing terms.", material: true }
    ])).freeze
    LegalDocument.send(:remove_const, :ALL)
    LegalDocument.const_set(:ALL, updated)
    travel_to(Date.new(2027, 1, 10)) { yield }
  ensure
    LegalDocument.send(:remove_const, :ALL)
    LegalDocument.const_set(:ALL, original)
  end

  test "every page shows its effective date and its history, with no draft notice; earlier versions stay readable" do
    get legal_path
    assert_select "#legal-documents li", LegalDocument::ALL.size
    LegalDocument::ALL.each_value do |document|
      get document.short_path || legal_document_path(document.slug)
      assert_response :success, document.slug
      assert_select "h1", document.title
      assert_select "#effective-date", /Effective #{document.current.effective_on.to_fs(:long)}/
      assert_no_match(/This is a draft|pending legal review|may change before we take payments/, response.body)
      assert_no_match(/\{\{|to be confirmed|to be named before launch|DEV:/, response.body)
      assert_select "#change-history li a[href=?]", legal_document_path(document.slug, "2026-11-18")
      get legal_document_path(document.slug, "2026-11-18")
      assert_response :success
    end
    get terms_path
    assert_select "h1", "Terms of Service"
    get privacy_path
    assert_select "h1", "Privacy Policy"
    get legal_document_path("terms", "2001-01-01")
    assert_response :not_found
    get "/legal/nope"
    assert_response :not_found
  end

  test "the privacy policy and sub-processors name Google sign-in, an option, not a material change (ACC-10)" do
    get privacy_path
    assert_match "Signing in with Google:", response.body
    get legal_document_path("subprocessors")
    assert_select "td", "Google LLC"
    assert_not LegalDocument.privacy.version("2026-12-09").material, "nobody was asked to accept again for it"
  end

  test "the privacy policy covers contact messages and their copies in the support inbox (MKT-02)" do
    get privacy_path
    assert_match "through the contact form: two years", response.body
    assert_match "(except ones that look like spam) is also emailed to our support inbox, which is hosted by Google; when you ask us to delete your messages, we delete those emails too", response.body
  end

  test "signing up records the versions accepted, and when" do
    post user_registration_path, params: { user: { first_name: "Ana", last_name: "Silva", email: "ana@example.com", password: "long enough phrase", terms_of_service: "1" }, **form_guard_params("sign-up") }
    user = User.find_by!(email: "ana@example.com")
    assert_equal LegalDocument.current_versions.values_at("terms", "privacy"), [ user.terms_version, user.privacy_version ]
    assert_equal "2026-12-13", user.privacy_version # ready for paid plans
    assert user.terms_accepted_at
    acceptance = user.legal_acceptances.sole # launch spec 4.1: the evidence, append-only
    assert_equal [ "signup_form", "2026-12-13", "2026-12-13", "127.0.0.1" ], [ acceptance.via, acceptance.terms_version, acceptance.privacy_version, acceptance.ip_address ]
    assert_raises(ActiveRecord::ReadOnlyRecord) { acceptance.update!(via: "invite") }
  end

  test "the launch versions of the Terms and Privacy Policy are material: earlier acceptances are asked again, and logged" do
    user = users(:one)
    user.update_columns(terms_version: "2026-11-18", privacy_version: "2026-12-09")
    assert_equal %w[terms privacy], user.legal_documents_to_accept.map(&:slug)
    sign_in user
    get admin_clients_path
    assert_redirected_to legal_acceptance_path
    post legal_acceptance_path, params: { accept: "1" }, headers: { "User-Agent" => "TestBrowser/1.0" }
    assert_equal [ "2026-12-13", "2026-12-13" ], [ user.reload.terms_version, user.privacy_version ]
    assert_equal [ "reacceptance", "TestBrowser/1.0" ], [ user.legal_acceptances.sole.via, user.legal_acceptances.sole.user_agent ]
  end

  test "deleting an account keeps what was accepted, without the IP address or browser" do
    user = users(:two)
    user.accept_legal_terms!(context: { via: "reacceptance", ip_address: "203.0.113.9", user_agent: "X" })
    user.send(:scrub_names_left_elsewhere)
    assert_equal [ nil, nil, "2026-12-13" ], user.legal_acceptances.sole.then { [ _1.ip_address, _1.user_agent, _1.terms_version ] }
  end

  test "/legal/terms and /legal/privacy go to /terms and /privacy; earlier versions keep their addresses" do
    get legal_document_path("terms")
    assert_redirected_to "/terms"
    assert_response :moved_permanently
    get legal_document_path("privacy", lang: "es")
    assert_redirected_to "/privacy?lang=es"
    get legal_document_path("terms", "2026-11-18")
    assert_response :success
  end

  test "Spanish legal addresses go to the English pages, which say the English version controls" do
    { "/es/terms" => "/terms?lang=es", "/es/privacy" => "/privacy?lang=es", "/es/legal" => "/legal?lang=es",
      "/es/legal/security" => "/legal/security?lang=es", "/es/legal/acceptable-use" => "/legal/acceptable-use?lang=es",
      "/es/legal/data-processing" => "/legal/data-processing?lang=es", "/es/legal/subprocessors" => "/legal/subprocessors?lang=es",
      "/es/legal/terms" => "/terms?lang=es", "/es/legal/privacy" => "/privacy?lang=es" }.each do |from, to|
      get from
      assert_response :moved_permanently, from
      assert_redirected_to to
      follow_redirect!
      assert_response :success, to
      assert_select "#english-controls", /La versión en inglés es la que rige/
    end
    get "/es/legal/nope"
    assert_response :not_found
    get terms_path
    assert_select "#english-controls", false
    get "/es/users/sign_up"
    assert_select "label a[href=?]", "/terms?lang=es"
    assert_select "label a[href=?]", "/privacy?lang=es"
    get "/es"
    assert_select "#legal-links a[href=?]", "/terms?lang=es"
  end

  test "the footer names Shadetree and links the legal hub; the pricing page discloses renewal and refunds" do
    get pricing_path
    assert_select "footer p", /© \d{4} Shadetree · Legal/
    assert_select "footer a#footer-legal[href=?]", legal_path
    assert_match "Paid plans renew automatically each month or year until you cancel in Settings → Plan.", response.body
    assert_match "We don’t refund partial periods, including unused months of a yearly plan.", response.body
    assert_select "a[href=?]", terms_path(anchor: "billing")
    assert_select "#pricing-small-print a[href=?]", terms_path(anchor: "ending")
    assert_no_match(/\bforever\b|No contracts|no contract/, response.body)
  end

  test "a material update is accepted on the next visit to the app, then you carry on where you were going" do
    sign_in users(:one)
    with_material_terms_update do
      get admin_clients_path
      assert_redirected_to legal_acceptance_path
      follow_redirect!
      assert_select "li", /Terms of Service.*New billing terms/m
      post legal_acceptance_path
      assert_response :unprocessable_content
      post legal_acceptance_path, params: { accept: "1" }
      assert_redirected_to admin_clients_path
      assert_equal "2027-01-01", users(:one).reload.terms_version
      get admin_clients_path
      assert_response :success
    end
  end

  test "while a material update waits, lookups and frames are refused without saving where to return" do
    sign_in users(:one)
    with_material_terms_update do
      post search_admin_clients_path(format: :json), params: { q: "a" }
      assert_response :forbidden
      get new_admin_client_path(inline: 1), headers: { "Turbo-Frame" => "new_client" }
      assert_response :forbidden
      post admin_clients_path, params: { client: { display_name: "X" } }
      assert_redirected_to legal_acceptance_path
      assert_nil session[:after_legal_acceptance]
      post legal_acceptance_path, params: { accept: "1" }
      assert_redirected_to admin_root_path
    end
  end

  test "nothing to accept today: no prompt" do
    sign_in users(:one)
    get admin_root_path
    assert_response :success
    get legal_acceptance_path
    assert_redirected_to admin_root_path
  end

  test "legal links in the marketing footer, the app, client pages and client emails" do
    get root_path
    assert_select "#legal-links a[href=?]", terms_path
    assert_select "#legal-links a[href=?]", privacy_path
    assert_select "#legal-links a[href=?]", legal_path, text: "All legal documents"
    sign_in users(:one)
    get admin_root_path
    assert_select ".side-foot a[href=?]", privacy_path

    create_test_document_table
    business = businesses(:one)
    link = as_business(business) { ClientLink.issue!(create_test_document(business), actions: %w[approve]) }
    get client_link_path(link.token)
    get privacy_path
    assert_select "h2#clients"
    get client_link_path(link.token)
    assert_select "footer a[href=?]", privacy_url(anchor: "clients"), "Privacy (Shadetree)"

    mail = ClientMailer.with(business_id: business.id, to: "maria@example.com", recipient_name: "Maria").test_message
    assert_match %r{href="http://[^"]+/privacy#clients"}, mail.html_part.body.to_s
    assert_match %r{How your details are handled: http://\S+/privacy#clients}, mail.text_part.body.to_s
  end
end
