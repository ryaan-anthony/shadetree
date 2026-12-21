require "test_helper"

# QTE-05: Owners and Admins record an approval the client gave another way.
class Admin::QuoteApprovalsTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    @business = businesses(:one)
    @quote = as_business(@business) do
      maria = Client.create!(display_name: "Maria Lopez", contact_methods_attributes: [ { kind: "email", value: "maria@example.com" } ])
      Quote.start(client: maria).tap do
        _1.sync_line_items([ { "key" => "a", "name" => "Leaf cleanup", "quantity" => "1", "unit_price" => "180" } ])
        _1.save!
        _1.mark_sent!(by: users(:one), channel: "link")
      end
    end
  end

  def mark_approved(note: "Approved on the phone")
    post admin_quote_approval_path(@quote), params: { quote_response: { signer_name: "Maria Lopez", message: note } }
  end

  def sign_in_owner
    sign_in users(:one)
    post switch_admin_business_path, params: { business: @business.uid }
  end

  test "only Owners and Admins can mark a quote approved" do
    assert_permission_matrix(owner: true, admin: true, technician: false) { mark_approved }
  end

  test "records who did it and the note, tells the rest of the team, and doesn't email the client" do
    admin = member_with_role(:admin)
    sign_in_owner
    get admin_quote_path(@quote)
    assert_select "form[action=?] input[name='quote_response[signer_name]'][value='Maria Lopez']", admin_quote_approval_path(@quote)

    mark_approved
    assert_redirected_to admin_quote_path(@quote)
    approval = as_business(@business) { @quote.reload.approval }
    assert_equal [ "approved", users(:one).id, "Approved on the phone" ], [ @quote.status, approval.recorded_by_id, approval.message ]
    assert_nil approval.client_link_id

    perform_enqueued_jobs
    assert_equal [ [ admin.email ] ], ActionMailer::Base.deliveries.map(&:to)
    assert_equal "Quote #{@quote.number} marked approved by #{users(:one).full_name}", ActionMailer::Base.deliveries.sole.subject

    follow_redirect!
    assert_select "#responses-h", "Client response"
    assert_select "li[id^=response-]", /Approved.*recorded by #{users(:one).full_name} for Maria Lopez.*Approved on the phone/m
    assert_select "button", { text: /Mark approved/, count: 0 }
  end

  # QTE-11 (owner, 2026-12-19): one-tap choices fill in the note; Settings → Workflow edits them.
  test "Mark approved offers the business's choices, and a link to edit them for those who can" do
    sign_in_owner
    get admin_quote_path(@quote)
    assert_select "#approval-choices-list button.note-choice:not([data-picked])", 3
    assert_equal [ "By phone", "In person", "By email" ], css_select("#approval-choices-list button.note-choice").map { _1.text.squish }
    assert_select "#approval-choices-edit[href=?]", edit_admin_workflow_path(anchor: "approval-choices")
    assert_select "#quote-mark-approved textarea[name='quote_response[message]'][required][data-note-choices-target=note]"
    assert_empty css_select(".page-head .btn-primary").reject { _1.ancestors("dialog").any? }, "a sent quote has no Primary (a dialog's own submit aside)"
    assert_select "section[aria-labelledby=responses-h] button.btn-secondary[aria-haspopup=dialog]", /Mark approved/

    @business.update!(approval_choices: [])
    get admin_quote_path(@quote)
    assert_select "#approval-choices-list", 0, "no choices: it asks for a note as today"
    assert_select "#quote-mark-approved textarea[required]"

    admin = member_with_role(:admin)
    @business.update!(approval_choices: [ "By text" ])
    sign_in admin
    post switch_admin_business_path, params: { business: @business.uid }
    get admin_quote_path(@quote)
    assert_select "#approval-choices-list button", "By text"
    assert_select "#approval-choices-edit", 1, "Admins change settings too"
  end

  test "a note is required, and an answered quote can't be marked approved" do
    sign_in_owner
    mark_approved(note: "")
    assert_response :unprocessable_content
    # The dialog is open again on what was typed, with a staff-worded error.
    assert_select "[data-modal-open-value=true] #quote-mark-approved", /Add a note about how the client approved\./
    assert_select "#quote-mark-approved input[name='quote_response[signer_name]'][value='Maria Lopez']"
    assert_equal "sent", as_business(@business) { @quote.reload.status }

    mark_approved
    mark_approved
    assert_equal "Quote #{@quote.number} can't be marked approved: it's approved.", flash[:alert]
    assert_equal 1, as_business(@business) { @quote.responses.count }
  end

  # #495 (owner, 2026-12-01): the client declined, then said yes on the phone.
  test "a declined quote can be marked approved, and both answers stay on the record" do
    as_business(@business) { @quote.record_response!(:decline, message: "Too dear") }
    sign_in_owner
    get admin_quote_path(@quote)
    assert_select "button", text: /Mark approved/

    mark_approved(note: "Called back and said yes")
    assert_redirected_to admin_quote_path(@quote)
    assert_equal %w[approved declined approved], as_business(@business) { [ @quote.reload.status, *@quote.responses.order(:id).pluck(:kind) ] }
    follow_redirect!
    assert_select "li[id^=response-]", /Declined/
    assert_select "li[id^=response-]", /Approved.*recorded by #{users(:one).full_name}.*Called back and said yes/m
  end

  # #495: the help suggests archiving a declined quote; approving it brings it back to the lists.
  test "marking an archived declined quote approved unarchives it" do
    as_business(@business) do
      @quote.record_response!(:decline)
      @quote.archive!(by: users(:one))
    end
    sign_in_owner
    mark_approved
    assert_redirected_to admin_quote_path(@quote)
    assert_equal [ "approved", nil ], as_business(@business) { [ @quote.reload.status, @quote.archived_at ] }
    assert_includes as_business(@business) { Quote.filtered("approved", today: @business.today).pluck(:id) }, @quote.id
  end

  test "an approved quote is locked from editing" do
    sign_in_owner
    mark_approved
    get edit_admin_quote_path(@quote)
    assert_redirected_to admin_quote_path(@quote) # #590: its page, which points to Duplicate
    assert_match "Use Duplicate", flash[:alert]
    patch admin_quote_path(@quote), params: { quote: { title: "Changed" } }
    assert_redirected_to admin_quote_path(@quote)
    assert_nil as_business(@business) { @quote.reload.title }
  end

  test "another business's quote isn't found" do
    sign_in users(:two)
    assert_not_found_across_businesses { mark_approved }
  end
end
