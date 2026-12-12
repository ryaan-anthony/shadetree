# OPS-02: the business directory and each business's page. Opening a business is audited.
class Ops::BusinessesController < Ops::BaseController
  PER_PAGE = 25

  def index
    @directory = Ops::Directory.new(params)
    scope = @directory.businesses
    @total = scope.unscope(:select, :order, :includes).count
    @page = params[:page].to_i.clamp(1, [ (@total.to_f / PER_PAGE).ceil, 1 ].max)
    @businesses = scope.offset((@page - 1) * PER_PAGE).limit(PER_PAGE)
    @plans = Plan.order(:position, :id)
    # PAY-03: each listed business's payment account status (account-level, no client data).
    @payment_accounts = Tenancy.across_businesses(reason: "payment account status in the operator directory (OPS-02)") do
      PaymentAccount.connected.where(business_id: @businesses.map(&:id)).index_by(&:business_id)
    end
  end

  def show
    @business = Business.find_by!(uid: params[:id].to_s)
    @summary = Ops::BusinessSummary.new(@business)
    @notes = @business.operator_notes.includes(:author).newest_first
    @storage_cleanups = Tenancy.with_business(@business) { StorageCleanup.newest_first.limit(5).to_a } # #625
    audit!("business.viewed", business: @business)
  end
end
