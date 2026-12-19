require "application_system_test_case"

# #468: Previous and Next are inside each list's results frame, so pressing one replaces it.
# Focus goes back to the same button on the new page (or the other one at the first or last
# page), not the page body. The five lists share the partial and the controller.
class ListPaginationFocusSystemTest < ApplicationSystemTestCase
  setup do
    as_business(businesses(:one)) do
      (1..Admin::ClientsController::PER_PAGE + 1).each do |n|
        Client.create!(display_name: format("Paged client %03d", n), contact_methods_attributes: [ { kind: "phone", value: format("555-010-%04d", n) } ])
      end
    end
    visit new_user_session_path
    sign_in_with_form(users(:one).email, "password123")
    assert_text "Home"
  end

  test "Next and Previous pressed from the keyboard keep focus in the pagination" do
    visit admin_clients_path
    find("#client_results [data-pagination=next]").send_keys(:enter)
    # The last page: Next is disabled, so focus is on Previous.
    assert_selector "#client_results [data-pagination=next][disabled]"
    assert_selector "#client_results [data-pagination=previous]:focus"

    find("#client_results [data-pagination=previous]").send_keys(:enter)
    assert_selector "#client_results [data-pagination=previous][disabled]"
    assert_selector "#client_results [data-pagination=next]:focus"
  end

  test "PLT-26: paging onto a list that now fits on one page puts focus on its Showing line" do
    visit admin_clients_path
    find("#client_results [data-pagination=next]").send_keys(:enter)
    assert_selector "#client_results [data-pagination=previous]:focus"
    as_business(businesses(:one)) { Client.find_by!(display_name: "Paged client 001").destroy! }

    find("#client_results [data-pagination=previous]").send_keys(:enter)
    assert_no_selector "#client_results [data-pagination]"
    assert_selector "#client_results nav.pagination:focus", text: "Showing 1–#{Admin::ClientsController::PER_PAGE}"
  end
end
