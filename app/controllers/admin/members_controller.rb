# Change a member's role, deactivate or reactivate them (ACC-03, ACC-04 rules).
class Admin::MembersController < Admin::BaseController
  # OPS-03: what support may do while viewing as a member
  impersonation :allowed # never Owners' roles (ImpersonationSupport)
  requires_permission :manage_team
  before_action :set_member

  def update
    choice = params.require(:member).fetch(:role).to_s
    return deny_change(choice) unless current_membership.can_assign_role?(@member, choice)
    return redirect_to(admin_team_path, alert: "That person deleted their Shadetree account.") if @member.user.deleted? # ACC-06

    previous = @member.custom_role_record
    @member.assign_role_choice(choice)
    if @member.save
      if @member.saved_change_to_role_id?
        RoleEvent.record!(previous, "unassigned", by: current_user, member_id: @member.user_id) if previous
        RoleEvent.record!(@member.custom_role_record, "assigned", by: current_user, member_id: @member.user_id) if @member.custom_role?
      end
      redirect_to admin_team_path, notice: "#{@member.user.full_name} is now #{@member.role_name.match?(/\A[AEIOU]/i) ? "an" : "a"} #{@member.role_name}."
    else
      redirect_to admin_team_path, alert: @member.errors.full_messages.to_sentence
    end
  end

  # #583: someone with open visits is deactivated from a page that lists them and asks what
  # happens to them (reassign or leave unassigned); the team page's button goes there first.
  def deactivation
    return deny_change unless current_membership.can_change_access?(@member)
    return redirect_to(admin_team_path, alert: "You can't deactivate yourself.") if @member == current_membership
    return redirect_to(admin_team_path, notice: "#{@member.user.full_name} is already deactivated.") unless @member.active?

    @visits = @member.open_visits
    @others = reassign_choices
  end

  def deactivate
    return deny_change unless current_membership.can_change_access?(@member)
    return redirect_to(admin_team_path, alert: "You can't deactivate yourself.") if @member == current_membership

    choice = params[:open_visits].to_s.presence_in(%w[reassign unassign])
    reassign_to = (reassign_choices.find { _1.uid == params[:reassign_to].to_s } if choice == "reassign")
    # Their open visits need an answer; one booked since the page was opened is handled the same way.
    return redirect_to(deactivation_admin_member_path(@member)) if choice.nil? && @member.open_visits.any?
    return redirect_to(deactivation_admin_member_path(@member), alert: "Choose who takes over their visits.") if choice == "reassign" && reassign_to.nil?

    visits = @member.deactivate!(by: current_user, reassign_to:)
    redirect_to admin_team_path, notice: deactivated_notice(visits, reassign_to)
  rescue ActiveRecord::RecordInvalid, Visit::NotOpen, ActiveRecord::StaleObjectError => error
    message = error.is_a?(ActiveRecord::RecordInvalid) ? @member.errors.full_messages.to_sentence.presence || error.record.errors.full_messages.to_sentence : "One of their visits changed just now. Try again."
    redirect_to admin_team_path, alert: message
  end

  # BIL-01 (#579): a reactivated member counts toward the plan's team size again. Checked and
  # done under a lock on the business, so two tabs (or an invitation accepted at the same moment)
  # can't both take the last place.
  def reactivate
    return deny_change unless current_membership.can_change_access?(@member)
    return redirect_to(admin_team_path, alert: "That person deleted their Shadetree account.") if @member.user.deleted? # ACC-06

    refused = Business.transaction do
      business = Business.lock.find(current_business.id)
      entitlements = Entitlements.for(business)
      next entitlements.team_limit_message unless entitlements.within?(:team_members)

      @member.reactivate!
      nil
    end
    return redirect_to(admin_team_path, alert: refused) if refused

    redirect_to admin_team_path, notice: "#{@member.user.full_name} has access again as #{@member.role_name.downcase}."
  end

  private

  # Members are looked up through the current business only.
  def set_member
    @member = current_business.business_users.includes(:user).find_by!(uid: params[:id].to_s)
  end

  # Who can take over a leaving member's visits: everyone else active, for people who schedule.
  def reassign_choices
    return [] unless can?(:schedule)

    current_business.business_users.active.includes(:user).where.not(id: @member.id).sort_by { _1.user.full_name.downcase }
  end

  def deactivated_notice(visits, reassign_to)
    name = @member.user.full_name
    return "#{name} no longer has access." if visits.empty?
    if reassign_to
      told = " #{reassign_to.user.first_name.presence || reassign_to.user.full_name} was notified." unless reassign_to.user == current_user
      return "#{name} no longer has access. #{visits.size == 1 ? "Their open visit is" : "Their #{visits.size} open visits are"} now #{reassign_to.user.full_name}'s.#{told}"
    end

    nobody = visits.count { _1.assignments.reload.none? }
    leftover = nobody.zero? ? "" : " #{nobody == 1 ? "1 visit has" : "#{nobody} visits have"} nobody on it now: find #{nobody == 1 ? "it" : "them"} under Not assigned on the schedule."
    "#{name} no longer has access and is off #{helpers.pluralize(visits.size, "open visit")}.#{leftover}"
  end

  def deny_change(choice = nil)
    alert = if choice.to_s.start_with?("role:") && !current_business.entitlements.feature?(:custom_roles) then "Custom roles aren't included in your plan."
    elsif @member.owner? || choice.to_s == "owner" then "Only owners can change owners."
    else "You can only give roles, or change people, within what you can do yourself."
    end
    redirect_to admin_team_path, alert:
  end
end
