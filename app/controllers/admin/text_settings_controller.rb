# NTF-07: Settings → Text messages: which texts clients get, the hours automatic ones keep to, and
# how many are left this month. Without the plan (or in a trial), what it is and how to get it.
class Admin::TextSettingsController < Admin::BaseController
  impersonation :allowed # OPS-03
  requires_permission :business_settings
  before_action { @business = current_business }
  before_action { raise ActionController::RoutingError, "Not Found" unless TextPolicy.offered?(@business) } # not on sale yet

  def show = load_page

  def update
    return redirect_to(admin_text_settings_path, alert: "Text messages are part of the Business plan.") unless TextPolicy.available?(@business)

    given = params.expect(business: [ :text_hours_from, :text_hours_until, :text_any_time, :text_idle_action, :text_idle_reply, { text_choices: TextKind.settable.map { _1.key.to_sym } } ])
    choices = given.delete(:text_choices).to_h
    @business.assign_attributes(given)
    @business.text_choices = TextKind.settable.to_h { [ _1.key, choices.key?(_1.key) ? choices[_1.key] == "1" : _1.on?(@business) ] }
    if @business.save
      redirect_to admin_text_settings_path, notice: "Text messages saved."
    else
      load_page
      render :show, status: :unprocessable_content
    end
  end

  private

  def load_page
    @available = TextPolicy.available?(@business)
    @allowance = TextAllowance.for(@business) if @available
    @plan = Plan.listed.find { _1.features["sms"] }
  end
end
