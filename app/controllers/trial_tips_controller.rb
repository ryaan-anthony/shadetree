# #617: "Stop these tips" in the trial's tips emails (Billing::TrialTips): no sign-in, the link's
# signed token says whose. The page says where things stand and offers the button; nothing changes
# on a GET. A POST turns tips off (or back on, with on=1), for that person in every business;
# emails about the account and the trial's end aren't affected.
class TrialTipsController < ApplicationController
  public_page!
  layout "marketing"
  # Mail apps' one-click unsubscribe (RFC 8058) POSTs here without a form token; the signed token
  # in the address is what authorizes it, and all it can do is turn tips off or on.
  skip_forgery_protection only: :update

  before_action do
    @user = User.find_by_trial_tips_token(params[:token])
    render :not_found, status: :not_found unless @user
  end

  def show; end

  def update
    @user.update!(trial_tips_off: params[:on] != "1")
    redirect_to trial_tips_stop_path(token: params[:token]), status: :see_other
  end
end
