# QTE-10: "Ask the client to approve" on a job from a quote: work done beyond the quote (more than
# it has, lines added on site, #505) goes into an overrun change order, drafted for the office to
# check and send. Also the way to offer extra found once the job is complete. Office access only.
class Admin::JobChangeOrdersController < Admin::BaseController
  # OPS-03: what support may do while viewing as a member
  impersonation :allowed
  requires_permission :office

  def create
    job = Job.includes(:quote).find_by_param!(params[:job_id])
    return redirect_to(admin_job_path(job), alert: "#{job.number} isn't from a quote.") unless job.quote
    return redirect_to(admin_job_path(job), alert: "#{job.number} is cancelled.") if job.status == "cancelled"

    order = QuoteChangeOrder.draft_work_done!(job, by: current_user, asked_again: true) ||
            QuoteChangeOrder.start!(job.quote, by: current_user, kind: "work_done", job:) # nothing logged: staff add the extra in the builder
    redirect_to edit_admin_quote_change_order_path(job.quote, order), notice: "Add what #{job.number} did beyond the quote, then send it to the client to approve."
  rescue QuoteChangeOrder::Refused => error
    redirect_to admin_job_path(job), alert: error.message
  end
end
