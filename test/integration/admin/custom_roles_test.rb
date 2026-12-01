require "test_helper"

# ACC-07: roles a business builds from the permission catalog, assigned like the built-in ones.
class Admin::CustomRolesTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper
  setup do
    @business = businesses(:one)
    @owner = users(:one)
    @business.update!(plan_overrides: { "features" => { "custom_roles" => true }, "limits" => { "team_members" => nil } })
    sign_in @owner
    post switch_admin_business_path, params: { business: @business.uid }
  end

  def create_role(name: "Dispatcher", permissions: %w[schedule field_work])
    post admin_roles_path, params: { role: { name:, permissions: [ "" ] + permissions } }
    as_business(@business) { Role.find_by(name:) }
  end

  def member_with_custom_role(role)
    user = User.create!(email: "custom-#{SecureRandom.hex(4)}@example.com", password: "password123", first_name: "Casey", confirmed_at: Time.current)
    BusinessUser.create!(user:, business: @business, role: "custom", role_id: role.id)
    user
  end

  def as_member(user)
    sign_out :user
    sign_in user
    post switch_admin_business_path, params: { business: @business.uid }
  end

  # One page per grantable permission.
  PAGES = { office: :admin_clients_path, schedule: :admin_schedule_path, field_work: :admin_my_day_path,
            business_settings: :edit_admin_business_path, manage_team: :admin_team_path }.freeze

  test "the catalog shows every role's permissions in plain words, grouped; built-ins are read-only" do
    get admin_roles_path
    assert_response :success
    %w[owner admin technician].each { assert_select "#role-#{_1}" }
    assert_select "#role-owner", /Owner only/
    assert_select "#role-admin a[href=?]", new_admin_role_path(from: "admin"), text: "Duplicate"
    assert_select "#role-owner a", text: "Duplicate", count: 0
    Permissions::GROUPS.each_key { assert_select "#role-admin dt", text: _1 }
    # QTE-07 (owner, 2026-11-22): Technicians quote the requests given to them; the office sends.
    assert_select "#role-technician", /drafts quotes for the requests given to them/
    assert_select "#role-technician li", /Quote the requests given to them.*\(yes\)/m
    assert_select "#role-technician li", /Send the quotes they drafted.*\(no\)/m
    get new_admin_role_path(from: "technician")
    assert_select "input#permission_quote_requests[checked]"
    assert_select "input#permission_send_own_quotes:not([checked])"
  end

  test "only Owners manage roles; Admins read them (owner, 2026-12-01)" do
    role = create_role
    sign_out :user
    assert_permission_matrix(owner: true, admin: true, technician: false) { get admin_roles_path }
    assert_permission_matrix(owner: true, admin: true, technician: false) { get edit_admin_role_path(role) }
    assert_permission_matrix(owner: true, admin: false, technician: false) { get new_admin_role_path }
    assert_permission_matrix(owner: true, admin: false, technician: false) { get new_admin_role_path(from: role.uid) }
    assert_permission_matrix(admin: false, technician: false, owner: true) do
      post admin_roles_path, params: { role: { name: "Lead #{SecureRandom.hex(2)}", permissions: [ "", "schedule" ] } }
    end
    assert_permission_matrix(owner: true, admin: false, technician: false) { get delete_admin_role_path(role) }
    assert_permission_matrix(admin: false, technician: false, owner: true) { delete admin_role_path(role) } # the Owner last: it deletes
    assert_not as_business(@business) { Role.exists?(role.id) }
  end

  test "an Admin finds Roles on Team and reads it, with nothing to change" do
    role = create_role
    as_member(member_with_role(:admin))
    get admin_team_path
    assert_select "a[href=?]", admin_roles_path, /Roles/
    get admin_roles_path
    assert_select "#roles-read-only", /Only an Owner can change roles/
    assert_select ".banner", count: 0
    assert_select "a[href=?]", new_admin_role_path, count: 0
    assert_select "a", text: "Duplicate", count: 0
    assert_select "a[href=?]", delete_admin_role_path(role), count: 0
    assert_select "a[href=?]", edit_admin_role_path(role), text: "View"
    get edit_admin_role_path(role)
    assert_select "header p, p", /Only an Owner can change roles or make new ones/
    assert_select "p", text: /Changes apply to everyone/, count: 0
    assert_select "form[action=?]", admin_role_path(role), count: 0
    assert_select "input[type=checkbox]", count: 0
    assert_select "#role-permissions li", /Book and move visits.*\(yes\)/m, "said in words, not a disabled box"
    assert_select "#role-permissions li", /See and manage all clients.*\(no\)/m
    assert_select "li", /Created with 2 permissions/, "the history stays"
    patch admin_role_path(role), params: { role: { name: "Changed", permissions: [ "", "office" ] } }
    assert_response :forbidden
    assert_equal "Dispatcher", role.reload.name
  end

  test "the invite form's role link shows to everyone who can open Roles, not only Owners" do
    lead = member_with_custom_role(create_role(name: "Team lead", permissions: %w[manage_team]))
    [ @owner, member_with_role(:admin), lead ].each do |user|
      as_member(user)
      get admin_team_path
      assert_select "form[action=?] a[href=?]", admin_invitations_path, admin_roles_path, { text: "See what each role can do" }, user.email
      get admin_roles_path
      assert_response :success
    end
  end

  test "Quotes points a quoting role to My day only if it can open My day" do
    as_member(member_with_custom_role(create_role(name: "Field quoter", permissions: %w[field_work quote_requests])))
    get admin_quotes_path
    assert_response :forbidden
    assert_select "a[href=?]", admin_my_day_path, "Go to My day"
    as_member(@owner)
    as_member(member_with_custom_role(create_role(name: "Quoter", permissions: %w[quote_requests])))
    get admin_quotes_path
    assert_response :forbidden
    assert_select "p", /Ask an owner or admin/
    assert_select "a[href=?]", admin_my_day_path, count: 0
  end

  test "the schedule permission says that making a job needs office access" do
    get new_admin_role_path
    assert_select "label[for=permission_schedule], label:has(#permission_schedule)", /Book and move visits.*making a new job needs/m
  end

  test "create from a built-in role, edit, and the history records it" do
    get new_admin_role_path(from: "admin")
    assert_select "input[name='role[name]'][value=?]", "Admin (copy)"
    assert_select "input#permission_office[checked]"
    role = create_role
    assert_equal %w[field_work schedule], role.permissions
    patch admin_role_path(role), params: { role: { name: "Dispatch", permissions: [ "", "schedule" ] } }
    assert_redirected_to admin_roles_path
    assert_equal [ "Dispatch", %w[schedule] ], [ role.reload.name, role.permissions ]
    get edit_admin_role_path(role)
    assert_select "li", /Renamed from Dispatcher\. No longer: Work their own assigned visits/
    assert_select "li", /Created with 2 permissions/
    tech = @business.business_users.find_by!(user: member_with_role(:technician))
    patch admin_member_path(tech), params: { member: { role: role.choice } }
    patch admin_member_path(tech), params: { member: { role: "technician" } }
    get edit_admin_role_path(role)
    assert_select "li", /Given to Technician/
    assert_select "li", /Taken from Technician/
  end

  test "Owner-only permissions, built-in names and empty roles are refused" do
    create_role(name: "Boss", permissions: %w[billing office])
    assert_response :unprocessable_content
    create_role(name: "admin", permissions: %w[office])
    assert_select ".error-text", /built-in role/
    create_role(name: "Nothing", permissions: [])
    assert_response :unprocessable_content
    assert_equal 0, as_business(@business) { Role.count }
  end

  test "each permission is enforced through a custom role, and nothing more is granted" do
    PAGES.each do |permission, page|
      as_member(@owner)
      role = create_role(name: "Only #{permission}", permissions: [ permission.to_s ])
      user = member_with_custom_role(role)
      as_member(user)
      PAGES.each do |other, other_page|
        get public_send(other_page)
        if other == permission
          assert_not_equal 403, response.status, "#{permission} should allow #{other_page}"
        else
          assert_response :forbidden, "#{permission} shouldn't allow #{other_page}"
        end
      end
      get admin_roles_path
      assert_response(permission == :manage_team ? :success : :forbidden, "only team managers read the roles (owner, 2026-12-01)")
      get new_admin_role_path
      assert_response :forbidden, "custom roles never manage roles (Owner-only)"
      get admin_plan_path
      assert_response(:forbidden) unless permission == :business_settings
    end
  end

  test "custom roles are given from the team page and in invitations, and take effect on the next request" do
    role = create_role
    tech = member_with_role(:technician)
    membership = @business.business_users.find_by!(user: tech)
    patch admin_member_path(membership), params: { member: { role: role.choice } }
    assert_redirected_to admin_team_path
    assert_equal [ "custom", role.id ], membership.reload.slice(:role, :role_id).values
    assert_match "is now a Dispatcher", flash[:notice]
    get admin_team_path
    assert_select "#member-#{membership.uid} option[selected][value=?]", role.choice

    perform_enqueued_jobs { post admin_invitations_path, params: { invitation: { email: "new@example.com", role: role.choice } } }
    invitation = as_business(@business) { Invitation.find_by!(email: "new@example.com") }
    assert_equal role.id, invitation.role_id
    assert_includes ActionMailer::Base.deliveries.last.text_part.body.to_s, "as a dispatcher"

    as_member(tech)
    get admin_schedule_path
    assert_response :success
    as_member(@owner)
    patch admin_role_path(role), params: { role: { name: "Dispatcher", permissions: [ "", "field_work" ] } }
    as_member(tech)
    get admin_schedule_path
    assert_response :forbidden, "the change applies on the next request"
  end

  test "Admins can give custom roles but never Owner; another business's role can't be given" do
    role = create_role
    theirs = as_business(businesses(:two)) { Role.create!(name: "Theirs", permissions: %w[office]) }
    admin = member_with_role(:admin)
    tech = member_with_role(:technician)
    membership = @business.business_users.find_by!(user: tech)
    as_member(admin)
    patch admin_member_path(membership), params: { member: { role: role.choice } }
    assert_equal role.id, membership.reload.role_id
    patch admin_member_path(membership), params: { member: { role: theirs.choice } }
    assert_equal role.id, membership.reload.role_id, "another business's role is refused"
    post admin_invitations_path, params: { invitation: { email: "x@example.com", role: theirs.choice } }
    assert_nil Invitation.unscoped.find_by(email: "x@example.com")
  end

  test "a custom role with team management can't hand out, or touch, more than it has, or promote itself" do
    # With quote_requests: built-in Technicians have it since 2026-11-22 (QTE-07).
    lead = create_role(name: "Team lead", permissions: %w[manage_team field_work quote_requests])
    user = member_with_custom_role(lead)
    me = @business.business_users.find_by!(user:)
    tech = @business.business_users.find_by!(user: member_with_role(:technician))
    admin = @business.business_users.find_by!(user: member_with_role(:admin))
    as_member(user)

    patch admin_member_path(me), params: { member: { role: "admin" } }
    assert_equal "custom", me.reload.role
    assert_match "within what you can do yourself", flash[:alert]
    patch admin_member_path(tech), params: { member: { role: "admin" } }
    assert_equal "technician", tech.reload.role
    assert_match "within what you can do yourself", flash[:alert]
    patch deactivate_admin_member_path(admin)
    assert admin.reload.active?, "an Admin has more than a team lead"
    post admin_invitations_path, params: { invitation: { email: "boss@example.com", role: "admin" } }
    assert_nil Invitation.unscoped.find_by(email: "boss@example.com")
    post admin_invitations_path, params: { invitation: { email: "crew@example.com", role: "technician" } }
    assert Invitation.unscoped.find_by(email: "crew@example.com"), "a technician is within a team lead's own permissions"
    get admin_team_path
    assert_select "#member-#{admin.uid} select", false
    assert_select "#member-#{tech.uid} option[value=admin]", false
  end

  # ACC-07 and QTE-07 (owner, 2026-11-22): without "Quote assigned requests", a team lead can't
  # give the Technician role (it isn't offered), but still invites people with roles within theirs.
  test "a team lead without quote_requests invites a visits-only role, and isn't offered Technician" do
    lead = create_role(name: "Team lead", permissions: %w[manage_team field_work])
    crew = create_role(name: "Crew", permissions: %w[field_work])
    get admin_roles_path
    assert_select "#role-#{lead.uid}-technician-hint", /Can't give the Technician role/
    assert_select "#role-#{crew.uid}-technician-hint", 0
    user = member_with_custom_role(lead)
    tech = @business.business_users.find_by!(user: member_with_role(:technician))
    as_member(user)

    get admin_team_path
    assert_select "select[name='invitation[role]'] option[value=technician]", 0, "not offered, rather than refused"
    assert_select "select[name='invitation[role]'] option[value=?]", crew.choice
    post admin_invitations_path, params: { invitation: { email: "crew@example.com", role: crew.choice } }
    assert_equal crew.id, Invitation.unscoped.find_by!(email: "crew@example.com").role_id
    post admin_invitations_path, params: { invitation: { email: "tech@example.com", role: "technician" } }
    assert_nil Invitation.unscoped.find_by(email: "tech@example.com")
    # Removing access isn't granting it: they deactivate and reactivate Technicians (owner, 2026-11-22).
    get admin_team_path
    assert_select "#member-#{tech.uid} form[action=?]", deactivate_admin_member_path(tech)
    assert_select "#member-#{tech.uid} select", 0, "but can't change their role"
    patch deactivate_admin_member_path(tech)
    assert_not tech.reload.active?
    get admin_team_path
    assert_select "form[action=?]", reactivate_admin_member_path(tech)
    patch reactivate_admin_member_path(tech)
    assert tech.reload.active?
    patch admin_member_path(tech), params: { member: { role: crew.choice } }
    assert_equal "technician", tech.reload.role, "changing a Technician's role still needs covering them"
    admin = @business.business_users.find_by!(user: member_with_role(:admin))
    patch deactivate_admin_member_path(admin)
    assert admin.reload.active?, "an Admin is still out of reach"
  end

  test "the invitation page shows a custom role's name" do
    role = create_role
    invitation = as_business(@business) { Invitation.create!(email: "casey@example.com", role: "custom", role_id: role.id, invited_by: @owner) }
    sign_out :user
    get invitation_path(invitation.token)
    assert_response :success
    assert_match(/dispatcher/i, response.body)
  end

  test "a role without office lands on the first page it can use, and sees only what it can open" do
    scheduler = member_with_custom_role(create_role(name: "Scheduler", permissions: %w[schedule]))
    nobody = member_with_custom_role(create_role(name: "Exporter", permissions: %w[export_data]))
    as_member(scheduler)
    get admin_root_path
    assert_redirected_to admin_schedule_path
    follow_redirect!
    assert_select ".side-nav a[href=?], nav a[href=?]", admin_schedule_path, admin_schedule_path
    assert_select "a[href=?]", admin_my_day_path, false
    assert_select "a", text: "Open job", count: 0

    as_member(nobody)
    get admin_root_path
    assert_response :success
    assert_select "h2, p", /Nothing here for your role yet/
  end

  test "only people who can work visits are offered as assignees" do
    scheduler = member_with_custom_role(create_role(name: "Scheduler", permissions: %w[schedule]))
    job = as_business(@business) { Job.create!(client: Client.create!(display_name: "Maria", contact_methods_attributes: [ { kind: "phone", value: "5550100100" } ]), title: "Mowing") }
    get new_admin_job_visit_path(job)
    assert_select "#visit_assignee_#{scheduler.id}", false
    assert_select "#visit_assignee_#{@owner.id}"
  end

  test "deleting a role in use asks where its members go, and moves them and pending invitations" do
    role = create_role
    other = create_role(name: "Lead tech", permissions: %w[office field_work])
    user = member_with_custom_role(role)
    post admin_invitations_path, params: { invitation: { email: "new@example.com", role: role.choice } }
    get delete_admin_role_path(role)
    assert_select "select#replacement option[value=?]", other.choice
    delete admin_role_path(role), params: { replacement: other.choice }
    assert_redirected_to admin_roles_path
    assert_not Role.unscoped.exists?(role.id)
    assert_equal other.id, @business.business_users.find_by!(user:).role_id
    assert_equal other.id, as_business(@business) { Invitation.find_by!(email: "new@example.com").role_id }
    assert as_business(@business) { RoleEvent.exists?(kind: "deleted") }
  end

  test "on a plan without custom roles, existing ones keep working but can't be changed or newly given" do
    role = create_role
    user = member_with_custom_role(role)
    tech = member_with_role(:technician)
    @business.update!(plan_overrides: { "limits" => { "team_members" => nil } })

    get admin_roles_path
    assert_select ".banner", /keep working/
    get edit_admin_role_path(role)
    assert_select "p", /part of a paid plan\. This one keeps working, but can't be changed/
    assert_select "input[type=checkbox]", count: 0
    get new_admin_role_path
    assert_redirected_to admin_roles_path
    patch admin_role_path(role), params: { role: { name: "Changed", permissions: [ "", "office" ] } }
    assert_equal "Dispatcher", role.reload.name
    patch admin_member_path(@business.business_users.find_by!(user: tech)), params: { member: { role: role.choice } }
    assert_equal "technician", @business.business_users.find_by!(user: tech).role
    assert_match "aren't included", flash[:alert]

    membership = @business.business_users.find_by!(user: user)
    patch deactivate_admin_member_path(membership)
    assert_not membership.reload.active?, "a member with a custom role can still be deactivated"
    patch reactivate_admin_member_path(membership)
    assert membership.reload.active?

    invitation = as_business(@business) { Invitation.create!(email: "late@example.com", role: "custom", role_id: role.id, invited_by: @owner) }
    late = User.create!(email: "late@example.com", password: "password123", first_name: "Late", confirmed_at: Time.current)
    assert_equal "technician", invitation.accept!(late).role, "nobody new gets a custom role after a downgrade"

    get delete_admin_role_path(role)
    assert_response :success, "old roles can still be deleted"

    as_member(user)
    get admin_schedule_path
    assert_response :success, "the role still works"
  end

  test "accepting an invitation with a custom role gives that role; the sidebar names it" do
    role = create_role
    invitation = as_business(@business) { Invitation.create!(email: "casey@example.com", role: "custom", role_id: role.id, invited_by: @owner) }
    user = User.create!(email: "casey@example.com", password: "password123", first_name: "Casey", confirmed_at: Time.current)
    membership = invitation.accept!(user)
    assert_equal [ "custom", role.id ], membership.slice(:role, :role_id).values
    as_member(user)
    get admin_my_day_path
    assert_select "#app-sidebar", /Dispatcher/
    assert_select "p", /on the team as a dispatcher/
  end

  test "notifications follow a custom role's permissions" do
    role = create_role(name: "Office", permissions: %w[office])
    user = member_with_custom_role(role)
    assert_includes NotificationType.for(@business.business_users.find_by!(user:)).map(&:kind), "new_request"
    assert_not_includes NotificationType.for(@business.business_users.find_by!(user: member_with_custom_role(create_role))).map(&:kind), "new_request"
  end
end
