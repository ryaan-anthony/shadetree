require "application_system_test_case"

# #497: on a phone (390 px) a long client name is cut short, but the "As soon as possible" badge
# beside it stays in view.
class RequestListAsapTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    as_business(businesses(:one)) do
      client = Client.create!(display_name: "Bartholomew Montgomery-Fitzwilliam of the Riverside Homeowners Association",
                              contact_methods_attributes: [ { kind: "email", value: "bart@example.com" } ])
      @request = ServiceRequest.create!(client:, source: "form", description: "Water heater leaking in the basement", timing: "As soon as possible")
    end
    visit new_user_session_path
    sign_in_with_form(@user.email, "password123")
    assert_text "Home"
  end

  test "a long name doesn't hide the badge at 390 px" do
    page.current_window.resize_to(390, 844)
    visit admin_service_requests_path
    badge = find("#request-#{@request.uid} [data-asap]", text: "As soon as possible")
    # The badge's middle is the badge itself, not clipped away or covered.
    shown = evaluate_script(<<~JS, badge)
      (function (el) {
        const r = el.getBoundingClientRect();
        const hit = document.elementFromPoint(r.left + r.width / 2, r.top + r.height / 2);
        return r.width > 0 && r.right <= window.innerWidth && (hit === el || el.contains(hit));
      })(arguments[0])
    JS
    assert shown, "the badge is cut off or hidden"
  ensure
    page.current_window.resize_to(1400, 1400) # the browser is shared: later tests expect desktop width
  end
end
