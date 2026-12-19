require "test_helper"

# PLT-26: one rule for the pager on the six lists. A list that fits on one page keeps its
# "Showing 1–6 of 6" line and hides Previous and Next (owner, 2026-12-19).
class Admin::ListPagerTest < ActionDispatch::IntegrationTest
  LISTS = %i[clients quotes jobs invoices requests help].freeze

  setup do
    @business = businesses(:one)
    @owner = users(:one)
    sign_in @owner
    post switch_admin_business_path, params: { business: @business.uid }
  end

  test "a list that fits on one page shows its count without Previous and Next" do
    pages = StaffPages.build(@business, @owner)
    LISTS.each do |key|
      get StaffPages.find(pages, key).path
      assert_response :success
      assert_select "nav.pagination", 1, "#{key} has the pager"
      assert_select "nav.pagination p", /Showing 1–\d+ of \d+/, "#{key} says how many it shows"
      assert_select "nav.pagination", text: /Previous|Next/, count: 0
    end
  end

  test "a list longer than a page keeps Previous and Next" do
    as_business(@business) do
      (Admin::ClientsController::PER_PAGE + 1).times { |n| Client.create!(display_name: "Paged client #{n}", contact_methods_attributes: [ { kind: "phone", value: format("555-010-%04d", n) } ]) }
      (Admin::SupportTicketsController::PER_PAGE + 1).times { |n| SupportTicket.open!(opened_by: @owner, subject: "Question #{n}", category: "question", body: "Hi") }
    end

    get admin_clients_path
    assert_select "nav.pagination button[form=client-filters][data-pagination=previous][disabled]"
    assert_select "nav.pagination button[form=client-filters][data-pagination=next]:not([disabled])"
    get admin_support_tickets_path
    assert_select "nav.pagination span[aria-disabled=true]", text: /Previous/
    assert_select "nav.pagination a[rel=next]"
  end

  test "an empty list has no pager" do
    get admin_support_tickets_path
    assert_select ".empty-title", "No questions yet"
    assert_select "nav.pagination", 0
  end
end
