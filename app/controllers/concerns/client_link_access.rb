# For every client-facing controller reached through a secure link (PLT-12, ADR 0016).
# Resolves the link from params[:token], refuses anything not active with a friendly page,
# then acts as the link's business for the rest of the request.
#
#   class Client::QuotesController < ApplicationController
#     include ClientLinkAccess
#     def approve
#       if client_link_action!(:approve) { @document.approve! }
#         redirect_to client_link_path(@client_link.token), notice: "Quote approved."
#       else
#         redirect_to client_link_path(@client_link.token), alert: "This quote was already answered."
#       end
#     end
#   end
module ClientLinkAccess
  extend ActiveSupport::Concern

  included do
    layout "client"
    public_page!
    # Order matters: headers, then the rate limit, apply even when the link is unknown or inactive.
    before_action :set_client_page_headers
    rate_limit to: 120, within: 1.minute, by: -> { request.remote_ip }, with: -> { too_many_requests }
    before_action :load_client_link
  end

  private

  def set_client_page_headers
    response.set_header("X-Robots-Tag", "noindex, nofollow")
    # Keep tokens out of the Referer other sites see. Not "no-referrer": with it, browsers send
    # "Origin: null" when the page's own forms submit natively (not through Turbo's fetch), and
    # Rails' CSRF origin check refuses them.
    response.set_header("Referrer-Policy", "same-origin")
  end

  def load_client_link
    @client_link = ClientLink.find_by_token(params[:token])
    return render_link_not_found unless @client_link

    @business = @client_link.business
    Current.business = @business
    @document = Tenancy.across_businesses(reason: "client link document") { @client_link.linkable }
    # #581: a quote's or invoice's page shows the business and location as the document was sent.
    @details = @document.try(:details, live: false)
    @contact = @details ? @details.contact : @document.try(:contact) # CAT-07: the document's location's details
    @sender = @details&.business || @business
    return render_link_unavailable unless @client_link.usable?

    render_not_ready if @document.try(:held_for_review?)
  end

  # #580: a document (or revision, or change) first sent while Shadetree checks a renamed business
  # isn't shown until an operator releases it: a plain page, without the business's name or brand.
  # Documents sent before the rename keep working, with the details they were sent with.
  def render_not_ready
    @business = @sender = @contact = @details = @document = nil
    render "client_links/not_ready"
  end

  # #491 (owner, 2026-12-01): a signed-in member of this link's business (an owner checking what
  # the client sees) gets a banner, isn't counted as a view and can't answer for the client. A
  # narrow, deliberate exception to "client pages ignore sign-in" (ACC-06, #317): nothing else on
  # these pages reads it, and a browser whose session has ended is signed out here as before.
  #
  # #618: except the member a test client is, on its documents: they're trying it on themselves
  # from their inbox, so they're the client there (counted, and their answer recorded). Any other
  # member is still only a staff viewer.
  def staff_viewer? = staff_viewer_membership.present? && !test_member_viewer?

  def test_member_viewer?
    return @test_member_viewer if defined?(@test_member_viewer)

    client = @document.try(:client) || @document.try(:quote)&.client || @document.try(:job)&.client
    @test_member_viewer = staff_viewer_membership.present? && TestClient.mine?(client, current_user)
  end

  # Whether that member can open the staff pages the banner links to (the quote, invoice or job,
  # and Mark approved there); technicians can't.
  def staff_viewer_office? = staff_viewer_membership&.can?(:office) || false

  def staff_viewer_membership
    return @staff_viewer_membership if defined?(@staff_viewer_membership)

    @staff_viewer_membership = (current_user.business_users.active.find_by(business: @business) if @business && user_signed_in?)
  end

  # Answers from a staff viewer aren't recorded: Mark approved on the quote records who did it.
  def refuse_staff_answer
    return unless staff_viewer?

    redirect_to client_link_path(@client_link.token),
                alert: "You're signed in to #{@business.name}, so nothing was recorded. Sign out to answer as the client; if your client said yes, use Mark approved."
  end

  # Runs a one-time action (approve, pay) at most once, only if this link allows it.
  def client_link_action!(action, &)
    @client_link.perform_once!(action, device: client_device, &)
  end

  def client_device = ClientDevice.describe(request.user_agent)

  def render_link_not_found
    render "client_links/not_found", status: :not_found
  end

  def render_link_unavailable
    render "client_links/unavailable", status: :gone
  end
end
