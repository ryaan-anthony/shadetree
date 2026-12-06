# OPS-01: telling someone about changes to their operator access, so a grant or a two-factor
# change they didn't make doesn't go unnoticed.
# OPS-02: telling every active operator when a new business signs up.
class OperatorMailer < ApplicationMailer
  before_action { @user = params[:user] }

  def granted = notify("You have Shadetree operator access")
  def two_factor_enabled = notify("Two-factor is on for your operator access")
  def two_factor_reset = notify("Your operator two-factor was reset")

  # One email per active operator, sent once the business has been saved. Business-level details
  # only: the business, its owner and its plan, never client data.
  def self.new_business_signed_up(business)
    Operator.active.includes(:user).find_each do |operator|
      with(user: operator.user, business:).new_business.deliver_later
    end
  end

  def new_business
    @business = params[:business]
    @owner = @business.owner
    @other_businesses = Business.where(owner: @owner).where.not(id: @business.id).count
    @total = Business.count
    @url = ops_business_url(@business)
    mail to: @user.email, subject: "#{environment_label}New business: #{@business.name}"
  end

  private

  def notify(subject)
    @url = ops_root_url
    mail to: @user.email, subject:
  end

  # Staging sends real email too, so its signups say so in the subject.
  def environment_label = ENV["APP_HOST"].to_s.start_with?("staging.") ? "[Staging] " : ""
end
