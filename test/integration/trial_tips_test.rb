require "test_helper"

# #617: "Stop these tips" from a trial tips email: no sign-in, a confirm page (a GET changes
# nothing), a POST turns tips off for that person (or back on); mail apps' one-click POST too.
class TrialTipsTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @token = @user.trial_tips_token
  end

  test "the page confirms, the button stops tips, and they can be turned back on" do
    get trial_tips_stop_path(token: @token)
    assert_response :success
    assert_select "h1", "Stop these tips?"
    assert_select "meta[name=robots][content=noindex]"
    assert_not @user.reload.trial_tips_off?, "a GET changes nothing"

    post trial_tips_stop_path, params: { token: @token }
    assert_redirected_to trial_tips_stop_path(token: @token)
    assert @user.reload.trial_tips_off?
    follow_redirect!
    assert_select "h1", "Tips are off"
    assert_select "#trial-tips", /reminders before a trial ends, still come/

    post trial_tips_stop_path, params: { token: @token, on: "1" }
    assert_not @user.reload.trial_tips_off?
  end

  test "a mail app's one-click unsubscribe works without a form token" do
    ActionController::Base.allow_forgery_protection = true
    post trial_tips_stop_path(token: @token), params: "List-Unsubscribe=One-Click", headers: { "Content-Type" => "application/x-www-form-urlencoded" }
    assert @user.reload.trial_tips_off?
  ensure
    ActionController::Base.allow_forgery_protection = false
  end

  test "a broken or tampered link is refused, changing nothing" do
    get trial_tips_stop_path(token: "#{@token}x")
    assert_response :not_found
    assert_select "h1", "This link doesn't work"
    post trial_tips_stop_path, params: { token: users(:two).signed_id(purpose: :something_else) }
    assert_response :not_found
    assert_not users(:two).reload.trial_tips_off?
  end
end
