# CLI-04: the request inbox. Requests from the public form (CLI-03) and ones staff log after a
# call or a visit, by status; opening one records who saw it; "Create quote" turns it into a
# draft, and "Create job" into a job (F2). Office work: technicians can't see requests.
class Admin::ServiceRequestsController < Admin::BaseController
  # OPS-03: what support may do while viewing as a member
  impersonation :allowed
  include FollowUpForm # CLI-07
  PER_PAGE = 50

  requires_permission :office
  before_action :set_request, only: %i[show status quote job]

  filters_by_location ServiceRequest, only: %i[index search] # CAT-07

  def index = load_list

  # PLT-19 (owner, 2026-11-23): search as you type. Results replace the list's frame; without
  # JavaScript (no frame), the whole page.
  def search
    load_list
    turbo_frame_request? ? render(partial: "results", layout: false) : render(:index)
  end

  def show
    # Turbo prefetches links on hover; only a real visit counts as seeing the request.
    @request.viewed_by!(current_user) unless request.headers["X-Sec-Purpose"] == "prefetch"
    @views = @request.views.includes(:user).order(viewed_at: :desc).to_a
    @note = ServiceRequestNote.new
  end

  def new
    @request = ServiceRequest.new(source: "phone", location: current_membership.document_location)
    @follow_up = start_follow_up(@request)
  end

  # Logged by staff: a client (picked, or added inline), one of their properties, the services,
  # what they need and how they got in touch; and, if someone's picked, who follows it up
  # (CLI-07), with warnings first as on the request page.
  def create
    attrs = params.expect(service_request: [ :client, :property, :source, :description, :timing, :location, { service_ids: [] } ])
    @request = ServiceRequest.new(created_by: current_user, source: attrs[:source], description: attrs[:description], timing: attrs[:timing],
                                  location: picked_location(attrs[:location]))
    @request.client = Client.active.find_by(uid: attrs[:client])
    @request.property = @request.client&.properties&.find_by(uid: attrs[:property])
    # In the order they were picked: an unordered where(uid:) returned them in any order (a flaky test).
    ids = Array(attrs[:service_ids]).map(&:to_s)
    @request.services = CatalogItem.active.where(uid: ids).sort_by { ids.index(_1.uid) }
                                   .map { { "catalog_item_id" => _1.id, "name" => _1.name } }
    @request.errors.add(:client, "Choose a client, or add a new one.") unless @request.client
    fields = follow_up_fields
    assign = fields[:user_id].present?
    @follow_up = start_follow_up(@request).tap { _1.assign_attributes(follow_up_attributes(fields)) if assign }
    valid = @request.client && @request.valid?
    return render(:new, status: :unprocessable_content) unless valid && (!assign || @follow_up.valid?)
    return render(:new, status: :unprocessable_content) if assign && follow_up_warn?(@follow_up)

    ServiceRequest.transaction do
      @request.save!
      RequestFollowUp.assign!(@request, follow_up_attributes(fields), by: current_user) if assign
    end
    redirect_to admin_service_request_path(@request), notice: "Request from #{@request.client.display_name} logged#{" and given to #{@follow_up.user.full_name}" if assign}."
  rescue ActiveRecord::RecordInvalid, RequestFollowUp::NotOpen => error
    # Assigning failed after the checks above (a member removed meanwhile): the transaction
    # rolled the request back too, so the form shows again with everything typed.
    @follow_up.errors.add(:base, error.message.delete_prefix("Validation failed: ")) unless error.respond_to?(:record) && error.record == @follow_up
    render :new, status: :unprocessable_content
  end

  def status
    @request.move_to!(params[:status], by: current_user)
    redirect_to admin_service_request_path(@request), notice: "Marked #{@request.status_label.downcase}."
  rescue ArgumentError
    head :unprocessable_content
  end

  def quote
    if @request.client.archived?
      return redirect_to(admin_service_request_path(@request), alert: "#{@request.client.display_name} is archived. Restore them to quote this request.")
    end

    # CLI-04 (owner, 2026-11-22): one unsent draft at a time; another once it's been sent.
    quote = @request.create_quote!(by: current_user, once: true, refuse_archived: false)
    redirect_to edit_admin_quote_path(quote), notice: "Draft #{quote.number} from the request.#{@request.blank_line_note} Nothing is sent until you send it."
  rescue ServiceRequest::AlreadyQuoted => error
    drafter = error.quote.created_by
    by = " by #{drafter.full_name}" if drafter && drafter != current_user
    redirect_to edit_admin_quote_path(error.quote), notice: "This request already has a draft quote#{by}, #{error.quote.number}. Here it is: send it before starting another."
  end

  # #621: with Quotes off, a request becomes a job directly, pre-filled as a quote would be.
  # F2 (#655): with Quotes on too, for the office, until it's been quoted (then the quote makes the job).
  def job
    if @request.client.archived?
      return redirect_to(admin_service_request_path(@request), alert: "#{@request.client.display_name} is archived. Restore them to make a job from this request.")
    end
    if current_business.quotes_on? && @request.status == "quoted"
      return redirect_to(admin_service_request_path(@request), alert: "This request has a quote. Its job is made from the quote once it's approved.")
    end

    job = @request.create_job!(by: current_user)
    redirect_to admin_job_path(job), notice: "Job #{job.number} from the request. Check what's on it, then schedule it."
  rescue ArgumentError => error
    redirect_to admin_service_request_path(@request), alert: error.message
  end

  private

  def load_list
    @status = params[:status].presence_in(ServiceRequest::STATUSES) || "new"
    @assignee_choices = assignee_choices # CLI-07
    @assignee = assignee_filter
    @query = params[:q].to_s.strip.first(100)
    filtered = by_assignee(ServiceRequest.all)
    @counts = filtered.group(:status).count # for every request, whatever the search
    scope = filtered.where(status: @status).search(@query)
    @total_count = scope.count
    @total_pages = [ (@total_count.to_f / PER_PAGE).ceil, 1 ].max
    @page = params[:page].to_i.clamp(1, @total_pages)
    @requests = scope.recent.includes(:client, :property, :created_by, :location, follow_up: :user).with_attached_photos.offset((@page - 1) * PER_PAGE).limit(PER_PAGE)
    @requests.each { _1.follow_up&.association(:business)&.target = current_business } # one business (and location count) for every row
    @seen_by_me = ServiceRequestView.where(user: current_user, service_request_id: @requests.map(&:id)).pluck(:service_request_id).to_set
  end

  # CLI-07: the inbox's "Assigned to" filter: mine, nobody's, or one member's (by user id).
  def by_assignee(scope)
    case @assignee
    when nil then scope
    when "unassigned" then scope.where(status: ServiceRequest::OPEN_STATUSES).where.not(id: RequestFollowUp.select(:service_request_id))
    else scope.where(id: RequestFollowUp.where(user_id: @assignee == "mine" ? current_user.id : @assignee.to_i).select(:service_request_id))
    end
  end

  # The members the filter offers: whoever can be assigned (RequestFollowUp.assignable?), and
  # anyone who has a follow-up now; not the signed-in member (that's "Assigned to me").
  def assignee_choices
    holding = RequestFollowUp.distinct.pluck(:user_id)
    current_business.business_users.active.includes(:user).select { RequestFollowUp.assignable?(_1) || holding.include?(_1.user_id) }
                    .reject { _1.user_id == current_user.id }.map(&:user).sort_by { _1.full_name.downcase }
  end

  # ?assignee=: mine, unassigned, or one of those members (your own id is "mine"); anything
  # else shows everyone's.
  def assignee_filter
    value = params[:assignee].to_s
    return value if %w[mine unassigned].include?(value)
    return "mine" if value == current_user.id.to_s

    value if @assignee_choices.any? { _1.id.to_s == value }
  end

  def set_request = @request = ServiceRequest.includes(:client, :property, notes: :user, follow_up: %i[user assigned_by]).find_by_param!(params[:id])
end
