# CAT-07: Settings → Locations. The tab appears once a business has a second location; the first
# one is added from the Business tab (only on plans with the "locations" feature, BIL-01). The
# main location's details are the business profile's, so its form only names it. Each location
# lists who works there; each member's default location is where their new documents start.
class Admin::LocationsController < Admin::BaseController
  include BookedVisitsReview
  impersonation :allowed
  requires_permission :business_settings
  before_action :set_location, only: %i[edit update archive restore activate]

  def index
    unless current_business.multiple_locations?
      # #513: without the plan's locations, say so rather than redirect silently (never had a second one).
      return redirect_to(edit_admin_business_path, alert: ("More than one location isn't included in your plan." unless current_business.entitlements.feature?(:locations)))
    end

    locations = Location.ordered.includes(:members).to_a
    @locations, @archived = locations.partition { !_1.archived? }
    @members = current_business.business_users.active.includes(:user, :default_location).sort_by { _1.user.full_name.downcase }
    @working = @members.map(&:user_id).to_set # deactivated members aren't listed as working anywhere
  end

  def new
    return redirect_to(edit_admin_business_path, alert: Location.plan_message) unless current_business.entitlements.feature?(:locations)

    @location = Location.new
    @location.valid? # fills country, time zone and hours from the business
    @location.errors.clear
  end

  def create
    @location = Location.new(location_params)
    if save_with_members
      redirect_to admin_locations_path, notice: [ "#{@location.name} added. Set its hours on the Hours tab.", email_confirmation ].compact.join(" ")
    else
      render :new, status: :unprocessable_content
    end
  end

  def edit; end

  def update
    @location.assign_attributes(@location.primary? ? location_params.slice(:name) : location_params)
    # #584: a new time zone lists the booked visits first; they keep their clock times (ClockTimes).
    if zone_changing? && @location.valid? && review_zone_change?(Location.find(@location.id), from: zone_was, to: @location.time_zone)
      return render(:edit, status: :unprocessable_content)
    end

    saved = save_zone_change(@location) { save_with_members }
    return redirect_to(edit_admin_location_path(@location), alert: "The time zone was changed meanwhile, so nothing was saved. Here's how it is now.") if saved == :stale

    if saved
      redirect_to admin_locations_path, notice: [ "#{@location.name} saved.", email_confirmation ].compact.join(" ")
    else
      render :edit, status: :unprocessable_content
    end
  end

  def archive
    moved = @location.archive!.select(&:active?).map { _1.user.full_name }.sort_by(&:downcase)
    # #583: whose new documents now start somewhere else, said rather than changed silently
    moved_note = " New documents from #{moved.to_sentence} now start at #{current_business.working_location.name}." if moved.any?
    redirect_to admin_locations_path, notice: "#{@location.name} archived. Its quotes, jobs and invoices stay as they are.#{moved_note}"
  rescue ActiveRecord::RecordInvalid
    redirect_to admin_locations_path, alert: @location.errors.full_messages.to_sentence
  end

  def restore
    @location.restore!
    redirect_to admin_locations_path, notice: "#{@location.name} restored."
  rescue ArgumentError => error
    redirect_to admin_locations_path, alert: error.message
  end

  # #622: on a plan with one location, swap which one takes new work.
  def activate
    moved = @location.make_active!.select(&:active?).map { _1.user.full_name }.sort_by(&:downcase)
    moved_note = " New documents from #{moved.to_sentence} now start here." if moved.any?
    redirect_to admin_locations_path, notice: "#{@location.name} is now the location taking new work. Work already booked at the others carries on.#{moved_note}"
  rescue ArgumentError => error
    redirect_to admin_locations_path, alert: error.message
  end

  # A member's default location, from the team list on the index.
  def default_for
    member = current_business.business_users.find_by!(uid: params[:member].to_s)
    location = Location.active.find_by(uid: params[:default_location].to_s)
    member.update!(default_location: location)
    redirect_to admin_locations_path, notice: "New documents from #{member.user.full_name} start at #{(location || current_business.primary_location).name}."
  end

  private

  def set_location = @location = Location.find_by_param!(params[:id])

  # #673: a new email reaches clients once it's confirmed by link.
  def email_confirmation
    ContactEmailConfirmation.notice(ContactEmailConfirmation.request(@location, by: current_user), @location.email) if @location.saved_change_to_email?
  end

  def location_params
    permitted = params.require(:location).permit(:name, :address_line1, :address_line2, :city, :region, :postal_code, :country, :phone, :email, :timezone)
    # CAT-08: its own default taxes (ticked rates, maybe none), or the business's (nil).
    if params[:location].key?(:own_tax_rates)
      own = params[:location][:own_tax_rates] == "1"
      permitted[:tax_rate_ids] = own ? TaxRate.active.where(uid: Array(params[:location][:tax_rate_ids])).pluck(:id) : nil
    end
    permitted
  end

  # The members ticked on the form, if it was sent with the team list (only active members).
  def zone_was = ActiveSupport::TimeZone[@location.timezone_was.to_s] || current_business.time_zone

  def zone_changing? = @location.will_save_change_to_timezone? && zone_was.tzinfo.identifier != @location.time_zone.tzinfo.identifier

  def save_with_members
    Location.transaction do
      @location.save || raise(ActiveRecord::Rollback)
      if params[:location]&.key?(:member_ids)
        wanted = current_business.business_users.active.where(uid: Array(params[:location][:member_ids])).pluck(:user_id)
        @location.location_members.where.not(user_id: wanted).delete_all
        (wanted - @location.location_members.pluck(:user_id)).each { @location.location_members.create!(user_id: _1) }
      end
      true
    end
  end
end
