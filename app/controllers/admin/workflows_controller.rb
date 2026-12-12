# #621: how the business works. Requests and Quotes can each be switched off; Jobs and Invoices
# are always on. Asked once at setup (after naming the business; skipping keeps both on), then
# Settings → Workflow → How you work. A stage switched off is hidden (sidebar, Home, the setup
# checklist, the tour, new-item buttons), never deleted, and old links to its records still work.
# Turning Quotes off while some are waiting says how many first, and doesn't block.
class Admin::WorkflowsController < Admin::BaseController
  # OPS-03: what support may do while viewing as a member
  impersonation :allowed
  requires_permission :business_settings

  def edit
    @business = current_business
  end

  def update
    @business = current_business
    @business.assign_attributes(params.expect(business: %i[requests_enabled quotes_enabled]))
    if @business.will_save_change_to_quotes_enabled? && !@business.quotes_enabled? && params[:confirmed] != "1" && open_quotes.values.sum.positive?
      @open_quotes = open_quotes
      return render(:edit, status: :unprocessable_content)
    end

    if @business.save
      redirect_after_setup_step edit_admin_workflow_path, notice: "Saved. #{summary}"
    else
      render :edit, status: :unprocessable_content
    end
  end

  private

  # Quotes waiting on the business (drafts) or on clients (sent), for the warning.
  def open_quotes = @counts ||= { drafts: Quote.drafts.count, sent: Quote.where(status: "sent").count }

  def summary
    stages = [ ("Requests" if @business.requests_on?), ("Quotes" if @business.quotes_on?), "Jobs", "Invoices" ].compact
    "You work with #{stages.to_sentence}."
  end
end
