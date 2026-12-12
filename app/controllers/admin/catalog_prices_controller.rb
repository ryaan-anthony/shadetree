# #483: price several services on one page. Starter services (CAT-05) arrive without prices,
# so adding them leads here. Lists the active services still on "Price on quote"; a box left
# blank keeps its service that way (CAT-03), and services that already have a price aren't shown,
# so saving never changes a price someone set.
class Admin::CatalogPricesController < Admin::BaseController
  # OPS-03: what support may do while viewing as a member
  impersonation :allowed
  requires_permission :business_settings

  def show
    @items = unpriced_items
  end

  def update
    @items = unpriced_items
    typed = params.fetch(:prices, {})
    typed = {} unless typed.respond_to?(:key?)
    priced = @items.select do |item|
      value = typed[item.uid].to_s.strip
      next false if value.empty?

      item.unit_price = value
      item.confirm_large = (params[:confirm_large].respond_to?(:key?) && params[:confirm_large][item.uid]).to_s # #587: over $1,000,000 asks
      true
    end

    if priced.map(&:valid?).all? # every one, so each wrong box is marked
      CatalogItem.transaction { priced.each(&:save!) }
      redirect_after_setup_step admin_catalog_items_path, notice: saved_message(priced.size)
    else
      flash.now[:alert] = "Some prices couldn't be saved. Check the boxes marked below."
      render :show, status: :unprocessable_content
    end
  end

  private

  # A price that couldn't be read also leaves unit_price_cents nil, so it is kept on the list.
  def unpriced_items
    items = CatalogItem.active.where(unit_price_cents: nil).includes(:category).ordered.to_a
    items.sort_by.with_index { |item, index| [ item.category ? [ 0, item.category.position, item.category.name ] : [ 1 ], index ] }
  end

  def saved_message(count)
    label = current_business.unpriced_label # F2 (#655)
    return "No prices added. Your services stay \"#{label}\"." if count.zero?

    rest = @items.size - count
    "Saved #{helpers.pluralize(count, "price")}." + (rest.positive? ? " #{helpers.pluralize(rest, "service")} still #{rest == 1 ? "says" : "say"} \"#{label}\"." : "")
  end
end
