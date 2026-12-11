# Pages that check who may see a file on every request (client links, support tickets) send the
# browser on to it through the app's own file route, with a signed id that expires after
# `lifetime`, so the link in the page is never a permanent one. The file itself streams through
# the app from the storage bucket (ADR 0033): no link to the bucket is ever handed out.
module StoredFileRedirect
  extend ActiveSupport::Concern

  private

  # file: an attachment, a blob or a variant of one.
  def redirect_to_stored_file(file, lifetime:)
    expires_in lifetime - 1.minute, public: false # the browser may reuse the redirect meanwhile
    redirect_to stored_file_path(file, lifetime:)
  end

  def stored_file_path(file, lifetime:)
    if file.respond_to?(:variation)
      blob = file.blob
      rails_blob_representation_proxy_path(blob.signed_id(expires_in: lifetime), file.variation.key, blob.filename, disposition: :inline)
    else
      blob = file.is_a?(ActiveStorage::Blob) ? file : file.blob
      rails_service_blob_proxy_path(blob.signed_id(expires_in: lifetime), blob.filename, disposition: :inline)
    end
  end
end
