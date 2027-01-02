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
    users(:one).update_columns(terms_version: "2026-12-13") # fixtures have accepted the newest version, even one not in force yet
    travel_to(Date.new(2027, 1, 10)) { yield }
  ensure
    LegalDocument.send(:remove_const, :ALL)
    LegalDocument.const_set(:ALL, original)
  end

  test "every page shows its effective date and its history, with no draft notice; earlier versions stay readable" do
    get legal_path
    assert_select "#legal-documents li", LegalDocument::ALL.size
    LegalDocument::ALL.each_value do |document|
      get legal_document_path(document.slug)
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
    assert user.terms_accepted_at
  end

  test "the launch versions of the Terms and Privacy Policy are material: earlier acceptances are asked again" do
    travel_to Date.new(2026, 12, 20)
    user = users(:one)
    user.update_columns(terms_version: "2026-11-18", privacy_version: "2026-12-09")
    assert_equal %w[terms privacy], user.legal_documents_to_accept.map(&:slug)
    sign_in user
    get admin_clients_path
    assert_redirected_to legal_acceptance_path
    post legal_acceptance_path, params: { accept: "1" }
    assert_equal [ "2026-12-13", "2026-12-13" ], [ user.reload.terms_version, user.privacy_version ]
  end

  test "the Terms and Privacy Policy name the company from 2027-02-08; until then that version reads as upcoming" do
    user = users(:one)
    user.update_columns(terms_version: "2026-12-13", privacy_version: "2026-12-13")
    travel_to Time.utc(2027, 2, 7, 12)
    assert_empty user.legal_documents_to_accept
    get terms_path
    assert_select "article", text: /Second Hat/, count: 0
    get legal_document_path("terms", "2027-02-08")
    assert_select "#effective-date", /Effective February 08, 2027 · not in effect yet/
    assert_select "[role=note]", /This version isn't in effect yet/
    get legal_document_path("terms", "2026-11-18")
    assert_select "[role=note]", /This version was replaced/

    travel_to Time.utc(2027, 2, 8, 12)
    [ terms_path, privacy_path ].each do |path|
      get path
      assert_select "article", /Second Hat, LLC, the company that runs Shadetree/
      assert_select "[role=note]", count: 0
    end
    assert_equal %w[terms], user.legal_documents_to_accept.map(&:slug)
    user.accept_legal_terms!
    assert_equal [ "2027-02-08", "2027-02-08" ], [ user.reload.terms_version, user.privacy_version ]
  end

  test "the pages claim nothing that isn't set up: no S3, no encryption before upload, no self-hosted analytics" do
    LegalDocument::ALL.each_value do |document|
      get legal_document_path(document.slug, "2026-12-13")
      assert_no_match(/Amazon S3|\bS3\b|encrypted before|before they leave|off-site|self-hosted|anonymous ID|analytics/i, response.body, document.slug)
    end
    get legal_document_path("subprocessors")
    assert_select "td", text: /Amazon SES: delivers the emails/
    assert_select "td", text: /Google Cloud Storage: stores our database backups/ # backups are in a Google Cloud Storage bucket, not AWS
    assert_select "td", text: /Cloudflare network and tunnel: delivers the Shadetree website/ # the tunnel carries all traffic (ADR 0023)
    assert_select "td", text: /Functional Software, Inc. \(Sentry\)/ # error reports (ADR 0027), scrubbed
    get privacy_path
    assert_match "Sentry (error monitoring", response.body
    assert_match "can pass through other countries", response.body
    get legal_document_path("data-processing")
    assert_match "database backups are stored with Google Cloud Storage", response.body
  end

  test "the footer names the company and links the legal hub; the pricing page discloses renewal and refunds" do
    get pricing_path
    assert_select "footer p", /© \d{4} Second Hat, LLC · Legal/
    assert_select "footer a#footer-legal[href=?]", legal_path
    assert_match "Subscriptions renew automatically, monthly or annually, until you cancel in Settings → Plan.", response.body
    assert_match "with no refunds for partial periods or unused months on yearly billing.", response.body
    assert_select "a[href=?]", terms_path(anchor: "billing")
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
