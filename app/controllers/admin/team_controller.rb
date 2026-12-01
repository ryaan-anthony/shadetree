# The team page: members, pending invitations and deactivated people (ACC-03).
class Admin::TeamController < Admin::BaseController
  # OPS-03: what support may do while viewing as a member
  impersonation :allowed
  requires_permission :manage_team

  def show
    memberships = current_business.business_users.with_attached_photo.includes(:user).order("users.first_name", "users.email")
    @active = memberships.active
    @deactivated = memberships.deactivated
    @invitations = Invitation.where(accepted_at: nil, revoked_at: nil).includes(:invited_by).order(created_at: :desc)
    @invitation = Invitation.new(role: "technician")
    @custom_roles = Role.ordered.to_a # ACC-07
    # ACC-09: changes teammates made to each profile, newest first, in one query
    @profile_history = ProfileEvent.where(business_user_id: memberships.map(&:id)).includes(:user).order(occurred_at: :desc, id: :desc).group_by(&:business_user_id)
    @support_visits = AuditEntry.support_visits(current_business) if current_membership.owner? # OPS-03
    @member_locations = member_locations if current_business.multiple_locations? # CAT-07
  end

  private

  # CAT-07 (#515): { user_id => names of the active locations they work at }, in the locations'
  # order, shown read-only beside each role. Locations are changed on Settings → Locations.
  def member_locations
    Location.active.ordered.includes(:location_members).each_with_object(Hash.new { _1[_2] = [] }) do |location, names|
      location.location_members.each { names[_1.user_id] << location.name }
    end
  end
end
