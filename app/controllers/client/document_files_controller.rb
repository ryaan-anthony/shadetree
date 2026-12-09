# A quote's or invoice's photos and files on the client page (QTE-03, PAY-02), served through the link so that
# revoking or expiring it also cuts off the files: each request is checked, then redirected
# to a short-lived file URL on the app (StoredFileRedirect).
class Client::DocumentFilesController < ApplicationController
  # OPS-03: what support may do while viewing as a member
  impersonation :read_only
  include ClientLinkAccess
  include StoredFileRedirect

  URL_LIFETIME = 5.minutes

  def show
    return render_link_not_found unless @document.is_a?(DocumentAttachments) && @document.model_name.element == params[:kind] && @document.client_visible?

    attachment = @document.attachments_attachments.find_by(id: params[:id]) or return render_link_not_found
    file = params[:size] == "web" && attachment.image? ? attachment.variant(:web) : attachment
    # The browser may reuse the redirect while the URL it points to is still valid, so revisiting
    # the page doesn't download every photo again.
    redirect_to_stored_file(file, lifetime: URL_LIFETIME)
  end
end
