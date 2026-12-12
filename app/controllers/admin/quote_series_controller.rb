# JOB-10: staff skip one visit of a repeating quote's series, or stop the series. JOB-13: the same
# for a repeating job's, from the job it was set up on. Office access only; the quote or job is
# found within the business, so another business's series aren't found.
class Admin::QuoteSeriesController < Admin::BaseController
  # OPS-03: what support may do while viewing as a member
  impersonation :allowed
  requires_permission :office

  before_action :set_series

  def skip
    @series.skip!(params[:occurrence], by: current_user)
    redirect_to back_to_series, notice: "Visit #{params[:occurrence].to_i} skipped."
  rescue JobSeries::Refused, Job::NotOpen => error
    redirect_to back_to_series, alert: error.message
  end

  def stop
    @series.stop!(after: params[:after], by: current_user)
    redirect_to back_to_series, notice: "Visits stopped. None are booked after #{helpers.local_date(@series.stopped_after)}."
  rescue JobSeries::Refused, Job::NotOpen => error
    redirect_to back_to_series, alert: error.message
  end

  private

  def set_series
    if params[:job_id]
      @job = Job.find_by_param!(params[:job_id])
      @series = @job.anchored_series or raise ActiveRecord::RecordNotFound
    else
      @quote = Quote.find_by_param!(params[:quote_id])
      @series = @quote.series or raise ActiveRecord::RecordNotFound
      raise ActiveRecord::RecordNotFound unless @quote.approved?
    end
  end

  def back_to_series = @job ? admin_job_path(@job, anchor: "series") : admin_quote_path(@quote, anchor: "series")
end
