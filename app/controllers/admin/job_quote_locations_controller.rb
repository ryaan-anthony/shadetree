# #585: a job moved to another location offers to move its quote too while the quote is a draft
# (a sent or approved quote keeps its location, prices and tax: the client has seen them).
class Admin::JobQuoteLocationsController < Admin::BaseController
  # OPS-03: what support may do while viewing as a member
  impersonation :allowed
  requires_permission :office

  def update
    job = Job.includes(:quote, :location).find_by_param!(params[:job_id])
    quote = job.quote
    return redirect_to(admin_job_path(job), alert: "This job has no quote.") unless quote
    return redirect_to(admin_job_path(job), alert: "#{quote.number} was sent, so it keeps its location.") unless quote.draft?

    quote.update!(location: job.location)
    redirect_to admin_job_path(job), notice: "#{quote.number} moved to #{job.location.name}. Its prices and tax are as they were: check them before sending."
  end
end
