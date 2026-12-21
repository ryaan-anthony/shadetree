# QTE-11 (owner, 2026-12-19): Settings → Workflow → "Recording an approval": the one-tap choices
# Mark approved offers on a sent quote. Added, renamed, reordered and removed in one save.
class Admin::ApprovalChoicesController < Admin::BaseController
  # OPS-03: what support may do while viewing as a member
  impersonation :allowed
  requires_permission :business_settings

  def update
    @business = current_business
    if @business.update(approval_choices: Array(params.fetch(:business, {}).permit(approval_choices: [])[:approval_choices]))
      redirect_to edit_admin_workflow_path(anchor: "approval-choices"), notice: "Saved the choices for recording an approval."
    else
      render "admin/workflows/edit", status: :unprocessable_content
    end
  end
end
