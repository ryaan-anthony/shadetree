# Add an industry's starter services to the catalog (CAT-05), then price them (#483).
class Admin::CatalogPresetsController < Admin::BaseController
  # OPS-03: what support may do while viewing as a member
  impersonation :allowed
  requires_permission :business_settings

  def show
    @industry = params[:industry].presence_in(Industry.keys) || current_business.industry
    @preset = IndustryPreset.for(@industry)
    @presets = IndustryPreset.where(industry: Industry.keys).sort_by { Industry.keys.index(_1.industry) }
  end

  def create
    preset = IndustryPreset.find_by!(industry: params[:industry].to_s.presence_in(Industry.keys))
    names = Array(params[:names]).compact_blank
    if names.empty?
      return redirect_to admin_catalog_presets_path(industry: preset.industry), alert: "Pick at least one service to add."
    end

    added = preset.add_to_catalog!(names)
    if added.none?
      return redirect_after_setup_step admin_catalog_items_path, notice: "Nothing new to add: those services are already in Services & prices."
    end

    # #483: they come without prices, so price them all on one page next (the checklist's
    # one-click add too, which returns Home from there).
    redirect_to admin_catalog_prices_path(from: ("setup" if from_setup?)),
                notice: "Added #{helpers.pluralize(added.size, "service")}. Now type the prices you know."
  end
end
