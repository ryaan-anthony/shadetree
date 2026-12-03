require "test_helper"

# #579: the emails a smaller plan's team size sends: "invitation withdrawn" to each invitee, and
# the list of changes to each Owner.
class TeamLimitMailersTest < ActionMailer::TestCase
  test "the invitee hears their invitation was withdrawn, with no link to follow" do
    mail = InvitationMailer.with(email: "sam@example.com", business_name: "Oakline", role_name: "Admin").withdrawn
    assert_equal [ "sam@example.com" ], mail.to
    assert_equal "Your invitation to Oakline was withdrawn", mail.subject
    assert_match "join Oakline on Shadetree as an admin", mail.text_part.body.to_s
    assert_match "ask the person who invited you", mail.html_part.body.to_s
  end

  test "the owner gets who was deactivated, the visits they were taken off, and the invitations withdrawn" do
    mail = BillingMailer.with(business: businesses(:one), user: users(:one), plan_name: "Free", limit: 2, still_over: false,
                              deactivated: [ { "name" => "Sam Field", "visits" => 2 }, { "name" => "Ana Lee", "visits" => 0 } ], withdrawn: [ "new@example.com" ]).team_reduced
    assert_equal "Test Business One's team now fits your Free plan", mail.subject
    text = mail.text_part.body.to_s
    assert_match "- Sam Field (taken off 2 open visits)", text
    assert_match "- Ana Lee\n", text
    assert_match "- new@example.com", text
    assert_no_match "Your owners alone", text
  end
end
