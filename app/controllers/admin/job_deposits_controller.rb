# #645 (owner, D1): Take a deposit on a job without a quote, as on a quote (PAY-07): a draft
# deposit invoice for a fixed amount or a percent of the job's total, at most what's still to bill
# less deposits not yet applied. Office access only; another business's jobs aren't found.
class Admin::JobDepositsController < Admin::BaseController
  # OPS-03: what support may do while viewing as a member
  impersonation :allowed
  requires_permission :office

  def create
    job = Job.find_by_param!(params[:job_id])
    invoice = QuoteDeposits.take!(job, kind: params[:deposit_kind] == "percent" ? "percent" : "amount", value: params[:amount], by: current_user)
    redirect_to edit_admin_invoice_path(invoice), notice: "Deposit invoice #{invoice.number} started for job #{job.number}. Send it when it's ready."
  rescue QuoteDeposits::Refused, ActiveRecord::RecordInvalid => error
    message = error.message.delete_prefix("Validation failed: ")
    flash[:deposit] = { "value" => params[:amount].to_s.first(20), "kind" => params[:deposit_kind].to_s.first(10), "message" => message }
    redirect_to admin_job_path(job), alert: "Couldn't take a deposit: #{message}"
  end
end
