# JOB-01: make the job for an approved quote (when the business doesn't do it automatically,
# or the automatic one didn't happen). A second press opens the same job.
#
# JOB-09: Create job opens a picker of what's still to do, each line ticked at
# its remaining quantity, which can be lowered. Its token makes a resubmitted picker open the job
# it made; asking for more than is to do is refused, naming the jobs that hold it.
class Admin::QuoteJobsController < Admin::BaseController
  # OPS-03: what support may do while viewing as a member
  impersonation :allowed
  requires_permission :office
  # #495: a `job` param that isn't a set of fields (a hand-made request) is refused, not a 500.
  before_action { head :bad_request if params.key?(:job) && !params[:job].is_a?(ActionController::Parameters) }
  before_action :set_quote

  def new
    return redirect_to(admin_quote_path(@quote)) unless @quote.approved?
    return redirect_to(admin_quote_path(@quote, anchor: "series"), alert: Job::RECURRING_MAKES_JOBS) if @quote.recurring? # JOB-10

    @lines = @quote.line_items.to_a
    @token = SecureRandom.base58(24)
  end

  def create
    property = @quote.client.properties.find_by(uid: params.dig(:job, :property).to_s) if params.dig(:job, :property).present?
    job = Job.from_quote!(@quote, by: current_user, picks: QuoteWork.picks_from(@quote, params[:picks]), token: params[:picker_token].to_s.first(64), property:)
    redirect_after_setup_step admin_job_path(job), notice: (job.previously_new_record? ? "Job #{job.number} created from quote #{@quote.number}." : nil) # #618
  rescue Job::NeedsProperty => error
    # #495: the picker again as it was sent (ticks, quantities, token), with the property marked.
    @lines = @quote.line_items.to_a
    @token = params[:picker_token].to_s.first(64).presence || SecureRandom.base58(24)
    @picks = params[:picks].respond_to?(:to_unsafe_h) ? params[:picks].to_unsafe_h : {}
    @property_error = error.message
    render :new, status: :unprocessable_content
  rescue Job::NotOpen, QuoteWork::Refused, ActiveRecord::RecordInvalid => error
    reason = @quote.client.archived? ? "#{@quote.client.display_name} is archived. Restore them first." : error.message.delete_prefix("Validation failed: ")
    redirect_to (@quote.approved? && !@quote.recurring? ? new_admin_quote_job_path(@quote) : admin_quote_path(@quote)), alert: "Couldn't make a job from quote #{@quote.number}: #{reason}"
  end

  private

  def set_quote = @quote = Quote.find_by_param!(params[:quote_id])
end
