# #625: how long screenshots on support tickets are kept (SupportFileRetention). They don't count
# toward any business; the daily run deletes older ones. Changes are audited.
class Ops::SupportFilesController < Ops::BaseController
  before_action :require_recent_verification

  def update
    days = params[:support_file_retention_days].to_i
    return redirect_to(ops_tickets_path, alert: "Choose one of the times listed.") unless SupportFileRetention::OPTIONS.key?(days)

    SupportFileRetention.change!(days, operator: current_user, request:)
    redirect_to ops_tickets_path, notice: "Support files are now kept for #{FileRetention.label(days)}."
  end
end
