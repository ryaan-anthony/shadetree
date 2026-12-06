require "test_helper"

class OperatorMailerTest < ActionMailer::TestCase
  setup do
    @business = businesses(:one)
    @operator = users(:two)
  end

  test "a new business email names the business, its owner and plan, and links to the console (OPS-02)" do
    mail = OperatorMailer.with(user: @operator, business: @business).new_business

    assert_equal [ @operator.email ], mail.to
    assert_equal "New business: #{@business.name}", mail.subject
    [ mail.html_part.body.to_s, mail.text_part.body.to_s ].each do |body|
      assert_includes body, @business.owner.email
      assert_includes body, @business.plan.name
      assert_includes body, "/ops/businesses/#{@business.uid}"
    end
  end

  test "staging says so in the subject (OPS-02)" do
    with_env("APP_HOST" => "staging.getshadetree.com") do
      mail = OperatorMailer.with(user: @operator, business: @business).new_business
      assert_equal "[Staging] New business: #{@business.name}", mail.subject
    end
  end

  test "it mentions the owner's other businesses (OPS-02)" do
    other = Business.where.not(id: @business.id).first
    other.update_columns(owner_id: @business.owner_id)
    mail = OperatorMailer.with(user: @operator, business: @business).new_business
    assert_includes mail.text_part.body.to_s, "This owner has 1 other business."
  end

  private

  def with_env(values)
    old = values.keys.to_h { |key| [ key, ENV[key] ] }
    values.each { |key, value| ENV[key] = value }
    yield
  ensure
    old.each { |key, value| ENV[key] = value }
  end
end
