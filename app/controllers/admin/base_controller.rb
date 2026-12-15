class Admin::BaseController < ApplicationController
  before_action :authenticate_user!
  include BusinessContext # first, so a sign-in that stops at new Terms still counts as using the business (BIL-08)
  before_action :require_current_legal_terms # MKT-03: a material change to the Terms or Privacy is accepted first
  include ConfirmedSender
  include LocationFilter # CAT-07
  before_action :require_business_setup
  before_action :refuse_suspended_business # OPS-04
  include Authorization # after setup, so users without a business are sent to create one
  layout "app"
  before_action { response.set_header("X-Robots-Tag", "noindex, nofollow") } # MKT-04: never in search results
  rescue_from(ClientLink::ClientErased) { redirect_back_or_to admin_root_path, alert: "This client's details were erased, so nothing more can be sent to them." }

  private

  def require_current_legal_terms
    return if impersonation || current_user.legal_documents_to_accept.none? # OPS-03: support can't accept for them

    # Lookups and frames get a plain refusal (and no session write); only a full page is worth
    # returning to after accepting.
    return head(:forbidden) unless request.format.html? && !turbo_frame_request? && !request.xhr?

    session[:after_legal_acceptance] = request.fullpath if request.get? || request.head?
    redirect_to legal_acceptance_path, status: :see_other
  end

  # #580: while Shadetree checks a renamed business, no client link is handed out anywhere (Copy
  # client link, the Send pages' copy boxes, Re-issue, change orders' Get the link): its client
  # email is held, and a link copied now would get round the check.
  helper_method def links_held? = current_business&.send_review_pending? || false

  def refuse_links_during_review(path) = redirect_to(path, alert: current_business.send_review_link_alert)

  # What staff are told after emailing a document: on its way, held for Shadetree's check (#580),
  # or over a new account's daily limit, so it goes tomorrow (#673).
  def email_sent_notice(email, what, to)
    if email&.daily_limit? then NewAccountLimits.held_notice(what, to)
    elsif email&.status == "held" then "#{Business::SEND_REVIEW_NOTICE} #{what} goes to #{to} once it's checked."
    else "#{what} is on its way to #{to}."
    end
  end

  # ACC-05: a page opened from the setup checklist (from=setup) goes back to it when done.
  helper_method def from_setup? = params[:from] == "setup"

  def redirect_after_setup_step(default, **options)
    redirect_to(from_setup? ? admin_root_path : default, **options)
  end

  # CAT-07: a location picked on a document form, if it's one new work can go to.
  def picked_location(uid) = (Location.active.find_by(uid: uid.to_s) if uid.present?)

  # A suspended business's members see who to contact, and can still switch to another business.
  # Its Owners can still see the plan and open Stripe's portal, so they can cancel (BIL-04).
  OPEN_WHILE_SUSPENDED_FOR_BILLING = [ %w[admin/plans show], %w[admin/billing show], %w[admin/billing portal] ].freeze

  def refuse_suspended_business
    return unless current_business&.suspended?
    return if controller_path == "admin/businesses" && %w[switch new create].include?(action_name)
    return if OPEN_WHILE_SUSPENDED_FOR_BILLING.include?([ controller_path, action_name ]) && Current.membership&.can?(:billing)

    render "admin/suspended", status: :forbidden
  end

  # Staff pages need a current business; without one, send the user to create it. Someone who
  # was on a team and whose access has ended is told so instead (#583): setup is only for people
  # who have never had a membership.
  def require_business_setup
    return if current_business

    redirect_to(access_ended? ? admin_access_ended_path : new_admin_business_path)
  end

  def access_ended? = current_business.nil? && !impersonation && current_user.business_users.exists?
end
