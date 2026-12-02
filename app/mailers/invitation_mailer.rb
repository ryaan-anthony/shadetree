class InvitationMailer < ApplicationMailer
  def invite
    business = Business.find(params[:business_id])
    Tenancy.with_business(business) do
      @invitation = Invitation.find(params[:invitation_id])
      @business = business
      @inviter = @invitation.invited_by unless @invitation.invited_by&.deleted? # ACC-06: not "Former member invited you"
      @url = invitation_url(@invitation.token)
    end
    mail to: @invitation.email, reply_to: @inviter&.email,
         subject: "#{@inviter&.full_name || "Someone"} invited you to #{@business.name} on Shadetree"
  end

  # BIL-05 (#579): a pending invitation that no longer fits after the plan's team size went down.
  # Plain values, since the invitation itself can't be opened any more.
  def withdrawn
    @business_name, @role_name = params.values_at(:business_name, :role_name)
    mail to: params[:email], subject: "Your invitation to #{@business_name} was withdrawn"
  end
end
