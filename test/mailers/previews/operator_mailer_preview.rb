# OPS-01/OPS-02: operator emails.
class OperatorMailerPreview < ActionMailer::Preview
  # OPS-02: a new business signed up.
  def new_business
    user = Operator.active.first&.user || User.order(:id).first
    OperatorMailer.with(user:, business_id: Business.order(:id).last&.id, other_businesses: 1, total: Business.count).new_business
  end
end
