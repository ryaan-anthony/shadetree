# Jobs (JOB-01): the list, a job's page, a job from scratch, and finishing or cancelling one.
# Technicians don't get here: they see jobs through their assigned visits (JOB-04).
class Admin::JobsController < Admin::BaseController
  # OPS-03: what support may do while viewing as a member
  impersonation :allowed, reads: %i[search]
  requires_permission :office
  # #495: a `job` param that isn't a set of fields (a hand-made request) is refused, not a 500.
  before_action { head :bad_request if params.key?(:job) && !params[:job].is_a?(ActionController::Parameters) }
  before_action :set_job, only: %i[show edit update complete cancel reopen]
  before_action :require_open, only: %i[edit update]

  PER_PAGE = 25

  filters_by_location Job, only: %i[index search] # CAT-07

  def index = load_list

  def search
    load_list
    render partial: "results", layout: false
  end

  def show; end

  # From scratch, for work agreed by phone (?client=<uid> preselects the client).
  def new
    client = Client.active.find_by(uid: params[:client])
    # #495 (owner, 2026-12-01): a client's only property is filled in; with several, the owner picks.
    @job = Job.new(client:, property: (client.properties.first if client&.properties&.one?), location: current_membership.document_location)
  end

  def create
    @job = Job.new(job_params.merge(created_by: current_user))
    @job.location = picked_location(params.dig(:job, :location))
    @job.client = Client.active.find_by(uid: params.dig(:job, :client).to_s)
    @job.property = @job.client&.properties&.find_by(uid: params.dig(:job, :property).to_s)
    @series = repeat_series
    if @job.client.nil?
      @job.errors.add(:client, "Choose a client, or add a new one.")
      render :new, status: :unprocessable_content
    elsif @series ? start_series : @job.save
      redirect_to admin_job_path(@job), notice: "Job #{@job.number} created.#{" Its visits are booked." if @series}"
    else
      render :new, status: :unprocessable_content
    end
  end

  def edit; end

  def update
    stale = params.dig(:job, :lock_version).present? && params.dig(:job, :lock_version).to_i != @job.lock_version
    @job.assign_attributes(job_params)
    @job.property = @job.client.properties.find_by(uid: params.dig(:job, :property).to_s) if params[:job]&.key?(:property)
    @job.location = picked_location(params.dig(:job, :location)) || @job.location if params[:job]&.key?(:location)
    @series = repeat_series
    if @series ? start_series : @job.save
      redirect_to admin_job_path(@job), notice: "Job #{@job.number} saved.#{" Its visits are booked." if @series}"
    else
      render :edit, status: :unprocessable_content
    end
  rescue QuoteWork::Refused => error # JOB-09: more than the quote has to do
    @job.errors.add(:base, error.message)
    render :edit, status: :unprocessable_content
  rescue ActiveRecord::StaleObjectError
    redirect_to edit_admin_job_path(@job), alert: "#{@job.number} was changed in another tab or by someone else. Here's the latest version."
  rescue ActiveRecord::RecordNotFound
    raise unless stale # a line removed in the other tab

    redirect_to edit_admin_job_path(@job), alert: "#{@job.number} was changed in another tab or by someone else. Here's the latest version."
  end

  def complete
    prices = prices_param # read before completing: a refusal rolls back, but not the loaded lines
    @job.complete!(by: current_user, done: done_param, prices:, confirm_large: params[:confirm_large] == "1", visit_choices: visits_param, hours: hours_param)
    # QTE-10: work beyond the quote waits for the client in a change order, or says why not yet.
    offer = if @job.work_done_refusal then " More was done than the quote has: ask the client once this is sorted. #{@job.work_done_refusal}"
    elsif @job.work_done_order then " Work beyond the quote is drafted as #{@job.work_done_order.label.downcase}: check it and send it to the client."
    end
    redirect_to admin_job_path(@job), notice: "Job #{@job.number} completed.#{offer}"
  rescue Job::NotOpen, QuoteWork::Refused, TimeTracking::Refused => error
    # #587: a quantity past the large limit opens the dialog again, as typed, to confirm.
    flash[:job_complete] = { "done" => done_param.to_h.transform_keys(&:to_s), "prices" => prices.to_h.transform_keys(&:to_s), "visits" => visits_param.to_h.transform_keys(&:to_s), "hours" => hours_param.to_h.transform_keys(&:to_s),
                             "message" => error.message } if error.is_a?(QuoteWork::LargeUnconfirmed)
    redirect_to admin_job_path(@job), alert: (error.message unless error.is_a?(QuoteWork::LargeUnconfirmed))
  end

  def cancel
    # QTE-09: what happens to its work: Rebook later (the default) or Not going ahead, with a note.
    @job.cancel!(by: current_user, reason: params[:reason], notify_client: params[:notify_client] != "0",
                 work: params[:work].presence || "rebook", note: params[:not_going_ahead_note])
    redirect_to admin_job_path(@job), notice: "Job #{@job.number} cancelled.#{helpers.discount_dropped_notice(@job.quote)}"
  rescue Job::NotOpen, Job::UnknownCancelChoice, QuoteWork::Refused, ActiveRecord::RecordInvalid => error
    redirect_to admin_job_path(@job), alert: error.message.delete_prefix("Validation failed: ")
  end

  def reopen
    @job.reopen!
    redirect_to admin_job_path(@job), notice: "Job #{@job.number} reopened."
  rescue Job::NotOpen, QuoteWork::Refused => error
    redirect_to admin_job_path(@job), alert: error.message
  end

  private

  # JOB-09: what was done on each line, from the Complete dialog ({ job line id => quantity }).
  def done_param
    rows = params[:done]
    return unless rows.respond_to?(:key?)

    @job.line_items.each_with_object({}) { |line, done| (value = rows[line.id.to_s].to_s.strip).match?(/\A-?\d*\.?\d+\z/) && done[line.id] = value }
  end

  # #643: the hourly lines' hours from the Complete dialog ({ job line id => hours }).
  def hours_param
    rows = params[:hours]
    return unless rows.respond_to?(:key?)

    TimeTracking.hourly_lines(@job).each_with_object({}) { |line, hours| (value = rows[line.id.to_s].to_s.strip).match?(/\A\d*\.?\d+\z/) && hours[line.id] = value }
  end

  # #643: each open visit Done or Not needed, from the Complete dialog ({ visit id => choice }).
  def visits_param
    rows = params[:visits]
    return unless rows.respond_to?(:key?)

    @job.visits.open.each_with_object({}) { |visit, choices| (choice = rows[visit.uid].to_s).in?(%w[done not_needed]) && choices[visit.id] = choice }
  end

  # JOB-09: prices typed at completion for lines added on site ({ job line id => amount }).
  def prices_param
    rows = params[:prices]
    return unless rows.respond_to?(:key?)

    @job.line_items.select(&:price_pending).to_h { [ _1.id, rows[_1.id.to_s].to_s ] }
  end

  # JOB-13: the Repeat card, ticked, on a job that can repeat (Quotes off, nothing booked yet).
  def repeat_series
    return unless params.dig(:job, :repeat) == "1" && @job.repeatable?

    series = params.dig(:job, :series)
    JobSeries.for_job(@job, series.is_a?(ActionController::Parameters) ? series.permit(*SERIES_FIELDS, crew_ids: []) : {})
  end

  SERIES_FIELDS = %i[frequency interval_months starts_on ends occurrences_count ends_on timing start_time window_end_time duration_hours].freeze

  # Saves the job and its series together, and books what's due; false with the reason on the job.
  def start_series
    valid = @job.valid?
    problem = @series.problem
    @job.errors.add(:base, problem) if problem
    return false unless valid && problem.nil?

    @series.start_for_job!(by: current_user)
    true
  rescue ActiveRecord::RecordInvalid, JobSeries::Refused, Job::NotOpen, Visit::NotOpen => error
    @job.errors.add(:base, error.message.delete_prefix("Validation failed: ")) unless error.is_a?(ActiveRecord::RecordInvalid) && error.record == @job
    false
  end

  def set_job = @job = Job.includes(:client, :property, :quote, line_items: :catalog_item).find_by_param!(params[:id])

  # A finished job is read-only until it's reopened.
  def require_open
    redirect_to admin_job_path(@job), alert: "#{@job.number} is #{@job.status_label.downcase}. Reopen it to make changes." unless @job.open?
  end

  # lock_version: a save from a tab opened before someone else's change is refused, not merged.
  def job_params = params.fetch(:job, {}).permit(:title, :po_reference, :instructions, :internal_notes, :lock_version,
                                                  line_items_attributes: %i[id _destroy catalog_item_uid name description quantity unit unit_price taxable confirm_large])

  def load_list
    @filter = params[:filter].presence_in(Job::FILTERS.keys) || "open"
    @query = params[:q].to_s.strip.first(100)
    scope = Job.filtered(@filter).search(@query)
    @total_count = scope.count
    @total_pages = [ (@total_count.to_f / PER_PAGE).ceil, 1 ].max
    @page = params[:page].to_i.clamp(1, @total_pages)
    @jobs = scope.includes(:client, :property, :quote, :location).order(created_at: :desc, id: :desc).offset((@page - 1) * PER_PAGE).limit(PER_PAGE).to_a
    @counts = Job.filter_counts unless request.post? # the tabs are outside the results frame
    @any_jobs = @total_count.positive? || Job.exists?
  end
end
