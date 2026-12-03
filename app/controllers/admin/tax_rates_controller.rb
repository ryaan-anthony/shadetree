# Tax rates (CAT-04), a tab of business settings.
class Admin::TaxRatesController < Admin::BaseController
  # OPS-03: what support may do while viewing as a member
  impersonation :allowed
  requires_permission :business_settings
  before_action :set_rate, only: %i[edit update archive restore]

  def index
    @rates = TaxRate.active.ordered
    @archived = TaxRate.archived.order(archived_at: :desc)
  end

  def new
    @rate = TaxRate.new(applies_by_default: TaxRate.active.none? || TaxRate.default_set.any?)
  end

  def create
    @rate = TaxRate.new(rate_params)
    if @rate.save
      redirect_to admin_tax_rates_path, notice: "#{@rate.label} added.#{name_warning}"
    else
      render :new, status: :unprocessable_content
    end
  end

  def edit; end

  # #586: a new percent keeps the rate and records the change; drafts holding the old one offer it.
  def update
    @rate.changed_by = current_user
    if @rate.update(rate_params)
      changed = @rate.percent_previously_changed? ? " Drafts with the old rate offer the new one; sent quotes and invoices keep the rate they had." : " Existing quotes and invoices keep the rate they had."
      redirect_to admin_tax_rates_path, notice: "#{@rate.label} saved.#{changed}#{name_warning}"
    else
      render :edit, status: :unprocessable_content
    end
  end

  def archive
    @rate.archive!
    redirect_to admin_tax_rates_path, notice: "#{@rate.label} archived. New documents won't use it; existing ones are unchanged."
  end

  def restore
    if @rate.update(archived_at: nil)
      default = @rate.applies_by_default ? " New quotes and invoices will apply it again." : ""
      redirect_to admin_tax_rates_path, notice: "#{@rate.label} restored.#{default}"
    else
      redirect_to admin_tax_rates_path, alert: @rate.errors.full_messages.to_sentence
    end
  end

  private

  def set_rate = @rate = TaxRate.find_by_param!(params[:id])

  # #586 (owner, 2026-12-02): a warning, not a refusal.
  def name_warning
    said = @rate.name_percent_mismatch or return
    " Its name says #{said}% but it charges #{@rate.percent_label}: you may want to rename it."
  end

  def rate_params = params.require(:tax_rate).permit(:name, :percent, :applies_by_default)
end
