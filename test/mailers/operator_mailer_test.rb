require "test_helper"

class OperatorMailerTest < ActionMailer::TestCase
  setup do
    @business = businesses(:one)
    @operator = users(:two)
  end

  test "a new business email names the business, its owner and plan, and links to the console (OPS-02)" do
    mail = new_business_mail
    assert_equal [ @operator.email ], mail.to
    assert_equal "New business: #{@business.name}", mail.subject
    [ mail.html_part.body.to_s, mail.text_part.body.to_s ].each do |body|
      assert_includes body, @business.owner.email
      assert_includes body, @business.plan.name
      assert_includes body, "/ops/businesses/#{@business.uid}"
      assert_includes body, "Businesses on Shadetree now: 7"
    end
  end

  test "it shows a trial, and says when industry or time zone aren't set (OPS-02)" do
    @business.update_columns(industry: nil, timezone: nil, trial_plan_id: @business.plan_id, trial_ends_at: Time.zone.local(2026, 12, 20))
    body = new_business_mail.text_part.body.to_s
    assert_includes body, "Industry: Not set"
    assert_includes body, "Time zone: Not set"
    assert_includes body, "until December 20, 2026"
  end

  test "it mentions the owner's other businesses (OPS-02)" do
    assert_includes new_business_mail(other_businesses: 1).text_part.body.to_s, "This owner has 1 other business."
    assert_not_includes new_business_mail(other_businesses: 0).text_part.body.to_s, "other business"
  end

  test "staging says so in the subject (OPS-02)" do
    with_env("APP_ENVIRONMENT" => "staging", "SENTRY_ENVIRONMENT" => nil) do
      assert_equal "[Staging] New business: #{@business.name}", new_business_mail.subject
    end
  end

  test "nothing is sent when the business is gone before the email goes out (OPS-02)" do
    mail = OperatorMailer.with(user: @operator, business_id: 0, other_businesses: 0, total: 1).new_business
    assert_nil mail.message.to
    assert_emails(0) { mail.deliver_now }
  end

  test "the counts are taken at signup and sent along (OPS-02)" do
    Operator.grant!(@operator)
    assert_enqueued_email_with OperatorMailer, :new_business,
                               params: { user: @operator, business_id: @business.id, other_businesses: Business.where(owner_id: @business.owner_id).where.not(id: @business.id).count, total: Business.count } do
      OperatorMailer.new_business_signed_up(@business)
    end
  end

  private

  def with_env(values)
    old = values.keys.to_h { |key| [ key, ENV[key] ] }
    values.each { |key, value| ENV[key] = value }
    yield
  ensure
    old.each { |key, value| ENV[key] = value }
  end

  def new_business_mail(other_businesses: 0)
    OperatorMailer.with(user: @operator, business_id: @business.id, other_businesses:, total: 7).new_business
  end
end
