require "test_helper"

# #483: pricing the services on "Price on quote" (usually just-added starter services) on one page.
class Admin::CatalogPricesTest < ActionDispatch::IntegrationTest
  setup do
    IndustryPreset.sync!
    @business = businesses(:one)
    @business.update_column(:industry, "cleaning")
    sign_in users(:one)
    post switch_admin_business_path, params: { business: @business.uid }
  end

  def items = as_business(@business) { CatalogItem.order(:name).to_a }
  def price_of(name) = as_business(@business) { CatalogItem.find_by!(name:).unit_price&.to_s }

  test "only owners and admins set prices" do
    sign_out :user
    assert_permission_matrix(owner: true, admin: true, technician: false) { get admin_catalog_prices_path }
    assert_permission_matrix(owner: true, admin: true, technician: false) { patch admin_catalog_prices_path, params: { prices: {} } }
  end

  test "adding starter services leads to one page of price boxes; blank ones stay Price on quote" do
    post admin_catalog_presets_path, params: { industry: "cleaning", names: [ "Standard clean", "Deep clean", "Inside fridge" ] }
    assert_redirected_to admin_catalog_prices_path
    assert_equal "Added 3 services. Now type the prices you know.", flash[:notice]
    follow_redirect!
    assert_select "h1", "Set your prices"
    by_name = items.index_by(&:name)
    %w[Standard\ clean Deep\ clean Inside\ fridge].each do |name|
      assert_select "label[for=?]", "price_#{by_name[name].uid}", /#{name}/
      assert_select "input[name=?]", "prices[#{by_name[name].uid}]"
    end

    patch admin_catalog_prices_path, params: { prices: { by_name["Standard clean"].uid => "120", by_name["Deep clean"].uid => " 249.50 ", by_name["Inside fridge"].uid => "" } }
    assert_redirected_to admin_catalog_items_path
    assert_equal "Saved 2 prices. 1 service still says \"Price on quote\".", flash[:notice]
    assert_equal [ "120.00", "249.50", nil ], [ price_of("Standard clean"), price_of("Deep clean"), price_of("Inside fridge") ]

    # The list offers the page again while something is unpriced, and it shows only those.
    get admin_catalog_items_path
    assert_select "a[href=?]", admin_catalog_prices_path, "Set your prices"
    get admin_catalog_prices_path
    assert_select "input[name^=prices]", 1
  end

  test "from the checklist, adding starters goes to prices and saving returns Home with the step done" do
    names = IndustryPreset.for("cleaning").item_list.map(&:name)
    post admin_catalog_presets_path, params: { industry: "cleaning", from: "setup", names: }
    assert_redirected_to admin_catalog_prices_path(from: "setup")
    follow_redirect!
    assert_select "#set-prices input[name=from][value=setup]"
    assert_select "a[href=?]", admin_root_path, "Skip for now"

    first = items.find { _1.name == names.first }
    patch admin_catalog_prices_path, params: { from: "setup", prices: { first.uid => "95" } }
    assert_redirected_to admin_root_path
    follow_redirect!
    assert_select "#setup-services .sr-only", "Done:"
  end

  test "a price it can't read is marked and nothing is saved" do
    a, b = as_business(@business) { [ CatalogItem.create!(name: "Window wash"), CatalogItem.create!(name: "Oven clean") ] }
    patch admin_catalog_prices_path, params: { prices: { a.uid => "40", b.uid => "lots" } }
    assert_response :unprocessable_content
    assert_select ".toast, [role=alert], .flash", /Some prices couldn't be saved/
    assert_select "input#price_#{b.uid}[aria-invalid=true][value=lots]"
    assert_select "#price_#{b.uid}_error", /Price is not a valid amount/
    assert_select "input#price_#{a.uid}[value='40.00']"
    assert_nil price_of("Window wash")

    assert_select "input#price_#{b.uid}[autofocus]"
    assert_select "input#price_#{a.uid}[autofocus]", 0

    patch admin_catalog_prices_path, params: { prices: { b.uid => "-5" } }
    assert_select "#price_#{b.uid}_error", /Price can't be negative/
    assert_nil price_of("Oven clean")

    # #548 review: a decimal comma isn't read as thousands, and a huge price is marked, not a crash.
    patch admin_catalog_prices_path, params: { prices: { a.uid => "12,50", b.uid => "100000000" } }
    assert_response :unprocessable_content
    assert_select "#price_#{a.uid}_error", "Price has a decimal comma. Use a dot for cents, like 12.50"
    assert_select "input#price_#{a.uid}[value='12,50'][autofocus]"
    assert_select "#price_#{b.uid}_error", /Price is too large/
    assert_equal [ nil, nil ], [ price_of("Window wash"), price_of("Oven clean") ]
  end

  test "a custom unit that starts with per isn't doubled" do
    item = as_business(@business) { CatalogItem.create!(name: "Carpet clean", unit: "custom", custom_unit: "per room") }
    get admin_catalog_prices_path
    assert_select "#price_#{item.uid}_unit", "per room"
  end

  test "prices already set, archived services and other businesses' services are left alone" do
    priced, archived = as_business(@business) { [ CatalogItem.create!(name: "Move-out clean", unit_price: "300"), CatalogItem.create!(name: "Old service").tap(&:archive!) ] }
    other = as_business(businesses(:two)) { CatalogItem.create!(name: "Their service") }
    get admin_catalog_prices_path
    assert_select "h2", "Every service has a price"
    assert_select "a[href=?]", admin_catalog_items_path, "Back to Services & prices"

    patch admin_catalog_prices_path, params: { prices: { priced.uid => "1", archived.uid => "2", other.uid => "3" } }
    assert_equal "No prices added. Your services stay \"Price on quote\".", flash[:notice]
    assert_equal "300.00", price_of("Move-out clean")
    assert_nil price_of("Old service")
    assert_nil as_business(businesses(:two)) { other.reload.unit_price }
  end
end
