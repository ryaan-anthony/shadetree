require "test_helper"

# ACC-03: invitations and membership management.
class Admin::TeamTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper

  setup do
    @business = businesses(:one)
    # These tests are about invitations and roles, not plan limits (BIL-01 tests those).
    [ @business, businesses(:two) ].each { _1.update!(plan_overrides: { "limits" => { "team_members" => nil } }) }
    @owner = users(:one)
  end

  def as_member(user, business = @business)
    sign_in user
    post switch_admin_business_path, params: { business: business.uid }
  end

  def invite(email, role: "technician")
    post admin_invitations_path, params: { invitation: { email:, role: } }
  end

  def invitation_for(email) = Tenancy.across_businesses(reason: "test") { Invitation.find_by!(email:) }

  test "the team page needs manage_team" do
    assert_permission_matrix(owner: true, admin: true, technician: false) { get admin_team_path }
  end

  test "it lists members, invitations and deactivated people" do
    as_member(@owner)
    invite("new@example.com")
    gone = member_with_role(:technician)
    @business.business_users.find_by!(user: gone).deactivate!

    get admin_team_path
    assert_select "#member-#{business_users(:one).uid}", /#{@owner.email}/
    assert_select "[id^=invitation-]", /new@example.com/
    assert_select ".card", /Deactivated.*#{gone.full_name}/m
  end

  # #462: an email address wraps as a unit, never mid-address; a very long one may break only
  # before the @.
  test "a member's email address is kept whole" do
    as_member(@owner)
    get admin_team_path
    local, domain = @owner.email.split("@")
    assert_select "#member-#{business_users(:one).uid} .email-whole", text: @owner.email do
      assert_select "span", text: local
      assert_select "wbr"
      assert_select "span", text: "@#{domain}"
    end
  end

  test "inviting sends an email naming the business and inviter" do
    as_member(@owner)
    assert_enqueued_emails(1) { invite("Crew@Example.com") }
    invitation = invitation_for("crew@example.com")
    perform_enqueued_jobs
    mail = ActionMailer::Base.deliveries.last
    assert_equal [ "crew@example.com" ], mail.to
    assert_match @business.name, mail.subject
    assert_match @owner.full_name, mail.subject
    assert_match "/invitations/#{invitation.token}", mail.body.encoded
  end

  test "members and pending invitations can't be invited twice" do
    as_member(@owner)
    invite(@owner.email.upcase)
    assert_match "already belongs to a member", flash[:alert]

    invite("twice@example.com")
    invite("twice@example.com")
    assert_match "already has an invitation", flash[:alert]
  end

  test "an expired invitation must be resent or revoked, not duplicated" do
    as_member(@owner)
    invite("again@example.com")
    travel 8.days do
      invite("again@example.com")
      assert_match "Resend or revoke", flash[:alert]
    end
  end

  test "the invitation email sends from a worker with no business context" do
    as_member(@owner)
    invite("worker@example.com")
    Current.reset
    assert_nil Current.business
    perform_enqueued_jobs
    assert_equal [ "worker@example.com" ], ActionMailer::Base.deliveries.last.to
  end

  test "admins can't invite owners; unconfirmed people can't invite at all" do
    as_member(member_with_role(:admin))
    invite("boss@example.com", role: "owner")
    assert_equal "Only owners can invite owners.", flash[:alert]

    unconfirmed = users(:unconfirmed)
    BusinessUser.create!(user: unconfirmed, business: @business, role: "admin")
    sign_out :user
    as_member(unconfirmed)
    # #516: the reason comes before the form, and its button waits, so nothing typed is lost
    get admin_team_path
    assert_select "#confirm-to-invite", /Confirm your email address to send invitations/
    assert_select "input[type=submit][value='Send invitation'][disabled]"
    assert_no_enqueued_emails { invite("x@example.com") }
    assert_match "Confirm your email", flash[:alert]

    sign_out :user
    as_member(@owner)
    get admin_team_path
    assert_select "#confirm-to-invite", count: 0
    assert_select "input[type=submit][value='Send invitation']:not([disabled])"
  end

  test "resend extends the expiry; revoke kills the link" do
    as_member(@owner)
    invite("late@example.com")
    invitation = invitation_for("late@example.com")
    travel 6.days do
      post resend_admin_invitation_path(invitation)
      assert_in_delta 7.days.from_now, invitation.reload.expires_at, 5.seconds
    end
    patch revoke_admin_invitation_path(invitation)
    sign_out :user
    get invitation_path(invitation.token)
    assert_response :gone
  end

  test "a new person accepts, sets a password and lands in the business, confirmed" do
    as_member(@owner)
    invite("newbie@example.com")
    invitation = invitation_for("newbie@example.com")
    sign_out :user

    get invitation_path(invitation.token)
    assert_select "input#user_email[value='newbie@example.com'][disabled]"
    post sign_up_invitation_path(invitation.token), params: { user: { first_name: "Nia", password: "a long password", terms_of_service: "1" } }
    assert_redirected_to admin_root_path

    user = User.find_by!(email: "newbie@example.com")
    assert user.confirmed?
    assert_equal [ LegalDocument.terms.current.version, LegalDocument.privacy.current.version ], [ user.terms_version, user.privacy_version ] # MKT-03
    assert_equal "technician", @business.business_users.find_by!(user:).role
    assert_equal @business.id, user.last_business_id
    assert invitation.reload.accepted_at
    follow_redirect!
    assert_redirected_to admin_my_day_path, "a technician lands on their day view (JOB-04)"
    follow_redirect!
    assert_select ".biz-switch", /#{@business.name}/
  end

  test "an existing account signs in first and then accepts" do
    as_member(@owner)
    invite(users(:two).email)
    invitation = invitation_for(users(:two).email)
    sign_out :user

    get invitation_path(invitation.token)
    assert_select "a", "Sign in to accept"
    post user_session_path, params: { user: { email: users(:two).email, password: "password123" } }
    assert_redirected_to invitation_path(invitation.token)
    post accept_invitation_path(invitation.token)
    assert_redirected_to admin_root_path
    assert @business.business_users.active.exists?(user: users(:two))
  end

  test "the welcome after accepting has one full stop when the business name ends in one (#486)" do
    @business.update!(name: "Greenline Lawn Co.")
    as_member(@owner)
    invite(users(:two).email)
    invitation = invitation_for(users(:two).email)
    sign_out :user
    sign_in users(:two)

    post accept_invitation_path(invitation.token)
    assert_equal "Welcome to Greenline Lawn Co.", flash[:notice]
  end

  test "signed in as someone else is explained, and accepting does nothing" do
    as_member(@owner)
    invite("someone@example.com")
    invitation = invitation_for("someone@example.com")
    sign_out :user
    sign_in users(:two)

    get invitation_path(invitation.token)
    assert_select ".banner", /for someone@example.com.*signed in as #{users(:two).email}/m
    post accept_invitation_path(invitation.token)
    assert_nil invitation.reload.accepted_at
  end

  test "expired and used invitations are refused" do
    as_member(@owner)
    invite("slow@example.com")
    invitation = invitation_for("slow@example.com")
    sign_out :user
    travel 8.days do
      get invitation_path(invitation.token)
      assert_response :gone
      assert_select "p", /expired/
    end
    get invitation_path("1" * Invitation::TOKEN_LENGTH)
    assert_response :not_found
  end

  test "deactivating ends access on the next request; reactivating restores the role" do
    tech = member_with_role(:admin)
    membership = @business.business_users.find_by!(user: tech)
    tech_session = open_session
    tech_session.post user_session_path, params: { user: { email: tech.email, password: "password123" } }
    tech_session.post switch_admin_business_path, params: { business: @business.uid }
    tech_session.get admin_team_path
    assert_equal 200, tech_session.response.status

    as_member(@owner)
    patch deactivate_admin_member_path(membership)
    assert_not membership.reload.active?

    tech_session.get admin_team_path
    assert_equal admin_access_ended_url, tech_session.response.location # #583: not business setup

    patch reactivate_admin_member_path(membership)
    assert_equal [ true, "admin" ], [ membership.reload.active?, membership.role ]
  end

  test "role changes follow the rules" do
    admin = member_with_role(:admin)
    tech = @business.business_users.find_by!(user: member_with_role(:technician))
    as_member(admin)
    patch admin_member_path(tech), params: { member: { role: "admin" } }
    assert_equal "admin", tech.reload.role
    patch admin_member_path(business_users(:one)), params: { member: { role: "technician" } }
    assert_equal "Only owners can change owners.", flash[:alert]
    patch deactivate_admin_member_path(business_users(:one))
    assert business_users(:one).reload.active?
  end

  test "the last owner can't be demoted, and you can't deactivate yourself" do
    as_member(@owner)
    patch admin_member_path(business_users(:one)), params: { member: { role: "admin" } }
    assert_match "last owner", flash[:alert]
    patch deactivate_admin_member_path(business_users(:one))
    assert_equal "You can't deactivate yourself.", flash[:alert]
  end

  test "another business's members and invitations are not found" do
    as_member(@owner)
    other_invite = as_business(businesses(:two)) { Invitation.create!(email: "x@two.test", role: "technician", invited_by: users(:two)) }
    assert_not_found_across_businesses { patch deactivate_admin_member_path(business_users(:two)) }
    assert_not_found_across_businesses { patch revoke_admin_invitation_path(other_invite) }
    assert_nil other_invite.reload.revoked_at
  end

  test "a revoke that lands after the page loaded still stops acceptance" do
    as_member(@owner)
    invite(users(:two).email)
    invitation = invitation_for(users(:two).email)
    sign_out :user
    sign_in users(:two)
    get invitation_path(invitation.token)
    Tenancy.across_businesses(reason: "test") { Invitation.find(invitation.id).revoke! }
    post accept_invitation_path(invitation.token)
    assert_response :gone
    assert_not @business.business_users.exists?(user: users(:two))
  end

  test "deleting a business deletes its invitations; deleting the inviter keeps them" do
    inviter = member_with_role(:admin)
    invitation = as_business(@business) { Invitation.create!(email: "keep@example.com", role: "technician", invited_by: inviter) }
    inviter.destroy!
    assert_nil invitation.reload.invited_by_id
    assert_difference -> { Tenancy.across_businesses(reason: "test") { Invitation.count } }, -1 do
      Business.find(@business.id).destroy!
    end
  end

  test "last active is recorded" do
    as_member(@owner)
    get admin_root_path
    assert business_users(:one).reload.last_active_at > 1.minute.ago
  end

  test "an invitation is resent at most once every few minutes (#510)" do
    as_member(@owner)
    assert_enqueued_emails(1) { invite("soon@example.com") }
    invitation = invitation_for("soon@example.com")

    assert_no_enqueued_emails { post resend_admin_invitation_path(invitation) }
    assert_redirected_to admin_team_path
    assert_match "a moment ago", flash[:info]
    follow_redirect!
    assert_select ".toast", /We sent an invitation to soon@example.com a moment ago/

    travel Invitation::RESEND_WAIT + 1.second do
      assert_enqueued_emails(1) { post resend_admin_invitation_path(invitation) }
      assert_match "Invitation resent", flash[:notice]
      # the wait counts from this resend
      assert_no_enqueued_emails { post resend_admin_invitation_path(invitation) }
      assert_match "a moment ago", flash[:info]
    end
  end

  test "accepted and revoked invitations can't be resent (#510)" do
    as_member(@owner)
    invite("gone@example.com")
    invitation = invitation_for("gone@example.com")
    patch revoke_admin_invitation_path(invitation)
    travel Invitation::RESEND_WAIT + 1.second do
      assert_no_enqueued_emails { post resend_admin_invitation_path(invitation) }
      assert_match "already accepted or revoked", flash[:alert]
      assert invitation.reload.revoked_at

      invite("joined@example.com")
      accepted = invitation_for("joined@example.com")
      accepted.update_columns(accepted_at: Time.current, last_sent_at: 1.hour.ago)
      assert_no_enqueued_emails { post resend_admin_invitation_path(accepted) }
      assert_match "already accepted or revoked", flash[:alert]
    end
  end
end
