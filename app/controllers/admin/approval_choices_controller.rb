# QTE-11 (owner, 2026-12-19): Settings → Workflow → "Recording an approval": the one-tap choices
# Mark approved offers on a sent quote. Added, renamed, reordered and removed in one save.
class Admin::ApprovalChoicesController < Admin::BaseController
  # OPS-03: what support may do while viewing as a member
  impersonation :allowed
  requires_permission :business_settings

  def update
    @business = current_business
    given = params[:business].is_a?(ActionController::Parameters) ? params[:business].permit(approval_choices: [])[:approval_choices] : nil
    if @business.update(approval_choices: Array(given))
      redirect_to edit_admin_workflow_path(anchor: "approval-choices"), notice: "Saved the choices for recording an approval."
    else
      render "admin/workflows/edit", status: :unprocessable_content
    end
  end
end
