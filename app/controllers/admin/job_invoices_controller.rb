# PAY-01: "Create invoice" on a job: a draft with the job's client, property, items, discount and
# taxes, opened in the builder. PAY-06: once completed, its unbilled lines as done
# (WorkBilling); with nothing to bill it's refused, saying why. PAY-08: progress=1
# bills part of an open job before it's done.
class Admin::JobInvoicesController < Admin::BaseController
  # OPS-03: what support may do while viewing as a member
  impersonation :allowed
  requires_permission :office

  def create
    job = Job.find_by_param!(params[:job_id])
    invoice = progress? ? WorkBilling.bill_progress!(job, by: current_user, discount: params[:discount], percent: params[:percent]) : Invoice.from_job!(job, by: current_user, discount: params[:discount])
    redirect_to edit_admin_invoice_path(invoice), notice: "#{progress? ? "Progress invoice" : "Invoice"} #{invoice.number} started from job #{job.number}."
  rescue ActiveRecord::RecordInvalid => error
    redirect_to admin_job_path(job), alert: "Couldn't start an invoice: #{error.record.errors.full_messages.to_sentence}"
  rescue Invoice::Unpriced, WorkBilling::Refused => error # JOB-09, PAY-06
    flash[:progress_percent] = { "value" => params[:percent].to_s.first(20), "message" => error.message } if error.is_a?(WorkBilling::BadPercent) # #506: the dialog opens again with it
    redirect_to admin_job_path(job), alert: "Couldn't start an invoice: #{error.message}"
  end

  private

  def progress? = params[:progress].present?
end
