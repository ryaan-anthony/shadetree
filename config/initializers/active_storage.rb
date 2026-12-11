# Uploads go through the app's own forms (e.g. the logo, CAT-02), which validate and clean
# the file. Direct uploads would let anyone create blobs with no such checks, so they're off.
#
# ADR 0033: files are served through the app (proxy mode, config/application.rb), never by a link
# to the storage bucket, so the routes that redirect to one are off too. What the app sends may be
# kept by the visitor's browser but never by a shared cache such as Cloudflare's: a deleted or
# erased file must not live on in one.
module PrivateFileCaching
  private

  def http_cache_forever(public: false, &) = super(public: false, &)
end

Rails.application.config.to_prepare do
  ActiveStorage::DirectUploadsController.before_action { head :not_found }
  [ ActiveStorage::Blobs::RedirectController, ActiveStorage::Representations::RedirectController ].each do |controller|
    controller.before_action { head :not_found }
  end
  [ ActiveStorage::Blobs::ProxyController, ActiveStorage::Representations::ProxyController ].each do |controller|
    controller.prepend(PrivateFileCaching)
    # A deleted file waiting its 30 days isn't served, even by an old link (StoragePurge.withheld?).
    controller.before_action { head :not_found if StoragePurge.withheld?(@blob) }
  end
  # ADR 0033: a deleted file's stored copy is purged 30 days later, some at once (StoragePurge).
  ActiveStorage::Blob.prepend(StoragePurge::BlobHooks)
  ActiveStorage::Attachment.prepend(StoragePurge::AttachmentHooks)
end

# PLT-13: stored files never act as code on our origin. Rails already serves HTML, SVG and XML
# as downloads of plain bytes; scripts and stylesheets join them, since the content security
# policy trusts our own origin for those. (Every upload path re-encodes photos or checks for a
# real PDF, so none of these should be stored at all.)
Rails.application.config.active_storage.content_types_to_serve_as_binary += %w[
  text/javascript application/javascript application/x-javascript application/ecmascript text/ecmascript
  text/x-javascript application/x-ecmascript text/jscript text/livescript text/javascript1.0 text/javascript1.1
  text/javascript1.2 text/javascript1.3 text/javascript1.4 text/javascript1.5
  text/css application/json application/wasm
]
