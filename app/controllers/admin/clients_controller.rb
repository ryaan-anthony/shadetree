# Client records and properties (CLI-01), and the searchable list (CLI-02). Technicians see
# clients only through their visits (field_work).
class Admin::ClientsController < Admin::BaseController
  # OPS-03: what support may do while viewing as a member
  impersonation :allowed, reads: %i[search matches] # POSTs only to keep search terms out of URLs
  PER_PAGE = 50
  PICKER_LIMIT = 8

  requires_permission :office
  before_action :set_client, only: %i[show edit update archive restore destroy picked mark_deliverable timeline]
  layout -> { inline? ? false : "app" }
  leaves_session_alone only: %i[search matches]

  # The list, unfiltered (or with ?tag=/?sort=/?archived=1 from links). Searching happens in
  # #search, so names, phones and addresses never appear in URLs.
  def index
    load_list
    @tag_options = Client.tag_options
    @any_archived = @showing_archived || Client.archived.exists? # PLT-19: the Archived tab
  end

  # POST, so search terms stay out of URLs, browser history and access logs (like #matches).
  # HTML answers the list's results frame; JSON answers the client picker (active only).
  def search
    respond_to do |format|
      format.html do
        load_list
        render partial: "results", layout: false
      end
      format.json do
        # #495: an empty search (the picker just opened) lists the most recently active clients.
        clients = search_query.empty? ? Client.active.where(erased_at: nil).order(last_activity_at: :desc, id: :desc) : Client.active.search(search_query).alphabetical
        clients = clients.includes(:contact_methods, :properties).limit(PICKER_LIMIT)
        render json: { clients: clients.map { helpers.client_picker_json(_1) } }
      end
    end
  end

  def show
    @timeline, @timeline_more = ClientEvent.page_for(@client) # CLI-05
  end

  # CLI-05: older timeline events, a page at a time, into the timeline's frame.
  def timeline
    before = @client.events.find_by!(uid: params[:before].to_s)
    @events, @more = ClientEvent.page_for(@client, before:)
    respond_to do |format|
      format.turbo_stream
      format.html { redirect_to admin_client_path(@client, anchor: "client-timeline") }
    end
  end

  def new
    @client = Client.new
    build_blank_rows
  end

  def create
    @client = Client.new(client_params)
    if (twin = Client.recent_twin(@client)) # #652: sent twice, the first one is the client
      return redirect_to picked_admin_client_path(twin, inline: 1) if inline?

      return redirect_to admin_client_path(twin), notice: "#{twin.display_name} was already added a moment ago."
    end
    if @client.save
      return redirect_to picked_admin_client_path(@client, inline: 1) if inline?

      redirect_after_setup_step admin_client_path(@client), notice: "#{@client.display_name} added."
    else
      build_blank_rows
      render :new, status: :unprocessable_content
    end
  end

  def edit
    return redirect_to(admin_client_path(@client), alert: "Their details were erased, so there's nothing to edit.") if @client.erased? # INS-02

    build_blank_rows
  end

  def update
    return redirect_to(admin_client_path(@client), alert: "Their details were erased, so there's nothing to edit.") if @client.erased? # INS-02

    if @client.update(client_params)
      redirect_to admin_client_path(@client), notice: "#{@client.display_name} saved."
    else
      build_blank_rows
      render :edit, status: :unprocessable_content
    end
  end

  def archive
    open_work = @client.open_work_summary # #585
    @client.archive!
    redirect_to admin_client_path(@client), notice: "#{@client.display_name} archived. Their history is kept.#{" Their open work (#{open_work}) stays as it is." if open_work}"
  end

  def restore
    return redirect_to(admin_client_path(@client), alert: "Their details were erased, so they stay archived.") if @client.erased?

    @client.restore!
    redirect_to admin_client_path(@client), notice: "#{@client.display_name} restored."
  end

  def destroy
    unless @client.deletable?
      return redirect_to admin_client_path(@client),
                         alert: "#{@client.display_name} has quotes, jobs or invoices, so they can't be deleted. Archive them instead."
    end

    @client.destroy!
    redirect_to admin_clients_path, notice: "#{@client.display_name} deleted."
  end

  # Staff fixed or confirmed an address that bounced (NTF-01): send to it again.
  def mark_deliverable
    method = @client.contact_methods.find(params[:contact_method_id])
    EmailSuppression.clear!(method.normalized)
    redirect_to admin_client_path(@client), notice: "#{method.value} can be emailed again."
  end

  # Existing clients sharing an email or phone with the form (R4), as a turbo stream that
  # replaces the form's suggestions. A POST so contact details never appear in URLs.
  def matches
    @inline = inline?
    scope = Client.matching(emails: params[:email], phones: params[:phone]).where.not(uid: params[:except].to_s)
    scope = scope.active if @inline # pickers never offer archived clients
    @matches = scope.includes(:contact_methods, :properties).alphabetical.limit(5)
    render turbo_stream: turbo_stream.update("client_matches", partial: "matches", locals: { matches: @matches, inline: @inline })
  end

  # The end of the inline flow: hands the client back to the picker that opened it (R3).
  def picked
    return render :picked_archived, layout: false if @client.archived?

    render layout: false
  end

  private

  def search_query = params[:q].to_s.strip.first(100)

  def load_list
    @query = search_query
    @tag = params[:tag].to_s.presence
    @sort = params[:sort].presence_in(Client::SORTS.keys) || "name"
    @showing_archived = params[:archived] == "1"

    scope = (@showing_archived ? Client.archived : Client.active).search(@query).tagged(@tag)
    @total_count = scope.count
    @total_pages = [ (@total_count.to_f / PER_PAGE).ceil, 1 ].max
    @page = params[:page].to_i.clamp(1, @total_pages)
    @clients = scope.sorted(@sort).includes(:contact_methods, :properties).offset((@page - 1) * PER_PAGE).limit(PER_PAGE)
    @any_clients = @total_count.positive? || Client.exists?
  end

  def inline? = params[:inline].present?
  helper_method :inline?

  def set_client = @client = Client.find_by_param!(params[:id])

  def client_params
    params.require(:client).permit(
      :display_name, :company_name, :notes, :tag_list, :tax_exempt, :no_texts,
      contact_methods_attributes: %i[id kind value label send_invoices position _destroy],
      properties_attributes: %i[id label address_line1 address_line2 city region postal_code country access_notes billing position _destroy]
    )
  end

  # The form always offers an empty email, phone and property to fill in.
  def build_blank_rows
    %w[email phone].each do |kind|
      @client.contact_methods.build(kind:) if @client.contact_methods.none? { _1.kind == kind && !_1.marked_for_destruction? }
    end
    @client.properties.build(country: current_business_country) if @client.properties.reject(&:marked_for_destruction?).empty?
  end

  helper_method def current_business_country = current_business.try(:country).presence || "US"
end
