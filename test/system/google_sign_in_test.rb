require "application_system_test_case"

# ACC-10: the Google button and pages in a browser: axe on each, "Keep me signed in" carried over,
# and the button at phone width.
class GoogleSignInSystemTest < ApplicationSystemTestCase
  include AxeHelpers
  include GoogleSignInHelpers

  test "sign-in, sign-up, the invitation page and the finish page pass axe, with the button" do
    business = businesses(:one)
    business.update!(plan_overrides: { "limits" => { "team_members" => nil } })
    invitation = Tenancy.with_business(business) { Invitation.create!(business:, email: "crew@gmail.com", role: "technician", invited_by: users(:one)) }
    with_google_sign_in do
      problems = [ new_user_session_path, new_user_registration_path, invitation_path(invitation.token) ].flat_map do |path|
        visit path
        assert_button "Continue with Google"
        axe_problems(path)
      end

      mock_google(email: "new.person@gmail.com", first: "Nora")
      visit new_user_registration_path
      click_on "Continue with Google"
      assert_text "Finish creating your account"
      problems += axe_problems("finish page")
      assert_empty problems, "axe found problems:\n#{problems.join("\n")}"

      find("#user_terms_of_service").check
      click_on "Create account"
      assert_current_path new_admin_business_path
    end
  end

  test "Keep me signed in rides along, and the button fits a phone" do
    users(:one).update_columns(google_uid: "g-sys")
    with_google_sign_in do
      page.driver.browser.manage.window.resize_to(360, 800)
      visit new_user_session_path
      button = find_button("Continue with Google")
      assert button.native.size.width <= 360
      check "Keep me signed in"
      mock_google(email: users(:one).email, uid: "g-sys")
      click_on "Continue with Google"
      assert_text "Here's where" # the home page (at phone width the menu is folded away)
      assert page.driver.browser.manage.cookie_named(UserSession::REMEMBER_COOKIE.to_s)
    end
  ensure
    page.driver.browser.manage.window.resize_to(1400, 1400)
  end
end
