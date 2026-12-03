# CAT-07: the location filter's choice, saved for the member and used by every list, the calendar
# and the dashboard until they change it. A PATCH, never a GET: a shared ?location= link shows that
# location once without changing anyone's saved filter (#590).
class Admin::LocationFiltersController < Admin::BaseController
  allow_any_member
  # OPS-03: support may switch what they're looking at, but never the member's saved choice; they
  # get that location for the one page instead.
  impersonation :read_only, reads: %i[update]

  def update
    choice = params[:location].to_s
    return redirect_to(return_path(location: choice), status: :see_other) if impersonation

    current_membership.update_column(:location_filter, choice) if current_business.multiple_locations? && valid_location_choice?(choice)
    redirect_to return_path, status: :see_other
  end

  private

  # Back to the page the filter was changed on: only a staff page of this app.
  def return_path(**extra)
    path = params[:return_to].to_s
    path = admin_root_path unless path.match?(%r{\A/admin(/|\?|\z)}) && !path.include?("//") && !path.match?(/[\r\n\\]/)
    extra.empty? ? path : [ path, extra.to_query ].join(path.include?("?") ? "&" : "?")
  end
end
