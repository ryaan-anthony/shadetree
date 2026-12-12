# #673: the page behind the link that confirms a business (or location) email
# (ContactEmailConfirmation). No account needed: whoever reads that inbox confirms it. The link
# opens a page with a button, so mail scanners that open links don't confirm it by themselves.
class ContactEmailConfirmationsController < ApplicationController
  public_page!
  layout "marketing"
  rate_limit to: 20, within: 1.hour, by: -> { request.remote_ip }, with: -> { too_many_requests(retry_after: 1.hour) }

  before_action :set_record

  def show; end

  def update
    Tenancy.with_business(business) { @record.confirm_email! }
    render :confirmed
  end

  private

  def set_record
    @record = ContactEmailConfirmation.find(params[:token])
    render :not_found, status: :not_found unless @record
  end

  helper_method def business = @record.is_a?(Location) ? @record.business : @record
end
