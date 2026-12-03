require "test_helper"

# #579: the console's home lists businesses over their plan's team size: seats used against the
# limit, days over and quotes held as drafts.
class Ops::TeamLimitCardTest < ActionDispatch::IntegrationTest
  test "businesses over their team limit are listed with seats, days over and held drafts" do
    sign_in_operator
    get ops_root_path
    assert_select "#over-team-limit", /Every business is within its plan's team size/

    business = businesses(:one)
    travel_to 3.days.ago do
      2.times { |i| BusinessUser.create!(user: User.create!(email: "crew#{i}@example.com", password: "password123", confirmed_at: Time.current), business:, role: "technician") }
    end
    as_business(business) do
      client = Client.create!(display_name: "Maria Lopez", contact_methods_attributes: [ { kind: "phone", value: "5550100100" } ])
      Quote.start(client:).tap { _1.save! }
      # A revision of a sent quote is a draft too, but it can still go out: not held.
      sent = Quote.start(client:).tap { _1.save! }
      sent.update_columns(status: "draft", revision: 2)
      QuoteSend.create!(quote: sent, business:, user: users(:one), channel: "link", revision: 1)
    end
    get ops_root_path
    assert_select "#over-team-limit li", 1
    assert_select "#over-team-limit li a[href=?]", ops_business_path(business), business.name
    assert_select "#over-team-limit li", /3 of 2 seats · 3 days over · 1 draft held/
  end
end
