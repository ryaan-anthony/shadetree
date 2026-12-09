require "test_helper"

# ADR 0033: stored files are served through the app, never by a link to the storage bucket, and
# never kept by a shared cache (Cloudflare's), so a deleted or erased file can't live on in one.
class StoredFilesTest < ActionDispatch::IntegrationTest
  setup do
    @blob = ActiveStorage::Blob.create_and_upload!(io: file_fixture("logo.png").open, filename: "logo.png", content_type: "image/png")
  end

  test "files and resized images stream through the app, kept by the browser only" do
    get rails_blob_path(@blob, disposition: "inline")
    assert_response :success
    assert_match %r{\A/rails/active_storage/blobs/proxy/}, rails_blob_path(@blob)
    assert_equal File.binread(file_fixture("logo.png")), response.body
    assert_match(/\bprivate\b/, response.headers["Cache-Control"])
    assert_no_match(/\bpublic\b/, response.headers["Cache-Control"])

    get rails_representation_path(@blob.variant(resize_to_limit: [ 10, 10 ]))
    assert_response :success
    assert_match(/\bprivate\b/, response.headers["Cache-Control"])
  end

  test "a deleted file waiting its 30 days isn't served, even by an old link; attached again, it is" do
    path = rails_blob_path(@blob, disposition: "inline")
    variant_path = rails_representation_path(@blob.variant(resize_to_limit: [ 10, 10 ]))
    StoredFilePurge.schedule(@blob)

    get path
    assert_response :not_found
    get variant_path
    assert_response :not_found

    as_business(businesses(:one)) { businesses(:one).sent_logos.attach(@blob) }
    get path
    assert_response :success
  end

  test "the routes that would redirect to the bucket answer 404" do
    get rails_blob_path(@blob).sub("/proxy/", "/redirect/")
    assert_response :not_found
    get rails_representation_path(@blob.variant(resize_to_limit: [ 10, 10 ])).sub("/proxy/", "/redirect/")
    assert_response :not_found
  end
end
