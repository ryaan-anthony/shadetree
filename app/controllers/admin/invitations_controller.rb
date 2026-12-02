# Invite people, resend and revoke invitations (ACC-03).
class Admin::InvitationsController < Admin::BaseController
  # OPS-03: what support may do while viewing as a member
  impersonation :blocked # an invitation would outlast the support session
  requires_permission :manage_team
  before_action :require_confirmed_sender, only: %i[create resend]
  before_action :set_invitation, only: %i[resend revoke]
  rate_limit to: 30, within: 1.hour, only: %i[create resend], by: -> { current_user.id },
             with: -> { redirect_to admin_team_path, alert: "That's a lot of invitations. Try again in a little while." }

  def create
    # The role is checked against the inviter's own rights before it's used (ACC-04).
    choice = params.dig(:invitation, :role).to_s.presence || "technician"
    # The invitee has no role yet: a stand-in with no permissions, so only the role given is checked.
    unless current_membership.can_assign_role?(BusinessUser.new(business: current_business, role: BusinessUser::CUSTOM), choice)
      return redirect_to admin_team_path, alert: choice == "owner" ? "Only owners can invite owners." : "That role can't be given here."
    end

    @invitation = Invitation.new(invitation_params.merge(BusinessUser.role_attributes(choice, current_business)).merge(invited_by: current_user))
    if @invitation.save
      @invitation.deliver!
      redirect_to admin_team_path, notice: "Invitation sent to #{@invitation.email}."
    else
      redirect_to admin_team_path, alert: @invitation.errors.full_messages.to_sentence
    end
  end

  def resend
    @invitation.resend!
    redirect_to admin_team_path, notice: "Invitation resent to #{@invitation.email}. It now expires in 7 days."
  rescue Invitation::TeamFull => error
    redirect_to admin_team_path, alert: error.message
  rescue Invitation::SentRecently # #510: nothing is sent, and nothing is wrong, so an info toast
    redirect_to admin_team_path, flash: { info: "We sent an invitation to #{@invitation.email} a moment ago. Give it a few minutes, " \
                                                "and ask them to check spam. You can resend after 5 minutes, or use Copy link to send it yourself." }
  rescue Invitation::NotResendable
    redirect_to admin_team_path, alert: "That invitation was already accepted or revoked, so it can't be resent."
  end

  def revoke
    @invitation.revoke!
    redirect_to admin_team_path, notice: "Invitation to #{@invitation.email} revoked."
  end

  private

  def set_invitation = @invitation = Invitation.find_by_param!(params[:id])

  def invitation_params = params.require(:invitation).permit(:email)
end
