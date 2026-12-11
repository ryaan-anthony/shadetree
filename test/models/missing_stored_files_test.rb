require "test_helper"

# ADR 0033: on staging, records from before the move to R2 name files that stayed on the old
# disk; a one-off task forgets them so pages don't show broken images. Never in production, and
# never when the bucket looks wrong.
class MissingStoredFilesTest < ActiveSupport::TestCase
  STAGING = { "APP_ENVIRONMENT" => "staging" }.freeze

  setup do
    @business = businesses(:one)
    @client = as_business(@business) { Client.create!(display_name: "Ana Ruiz", contact_methods_attributes: [ { kind: "phone", value: "5550100100" } ]) }
    png = Rack::Test::UploadedFile.new(file_fixture("logo.png"), "image/png")
    @job = as_business(@business) { Job.create!(client: @client, title: "Fence").tap { _1.attachments.attach(png, png) } }
    @old, @kept = as_business(@business) { @job.attachments.attachments.map(&:blob) }
    @variant = as_business(@business) { @job.attachments.attachments.find { _1.blob == @old }.variant(resize_to_limit: [ 10, 10 ]).processed }
    # As on staging: from before the move, on the old disk service, its file left on the old volume.
    @old.service.delete(@old.key)
    ActiveStorage::Blob.where(id: [ @old.id, @variant.image.blob.id ]).update_all(service_name: "local")
  end

  test "forgets the files from before the move, with their resized copies; the rest stay" do
    finder = MissingStoredFiles.new
    assert_equal [ @old.id, @variant.image.blob.id ].sort, finder.blobs.map(&:id).sort

    assert_equal 1, finder.forget!(finder.blobs, env: STAGING)

    assert_equal [ @kept ], as_business(@business) { @job.reload.attachments.map(&:blob) }
    assert_not ActiveStorage::Blob.exists?(@old.id)
    assert_not ActiveStorage::VariantRecord.exists?(blob_id: @old.id)
    assert @kept.service.exist?(@kept.key)
    assert_empty finder.blobs
  end

  test "refuses when a file stored since the move is missing: the bucket is the wrong one" do
    @kept.service.delete(@kept.key)
    finder = MissingStoredFiles.new
    assert_equal [ @kept ], finder.missing_since_the_move

    error = assert_raises(MissingStoredFiles::NotAllowed) { finder.forget!(finder.blobs, env: STAGING) }
    assert_match "check R2_BUCKET", error.message
    assert ActiveStorage::Blob.exists?(@old.id), "nothing forgotten"
  end

  test "never in production" do
    as_deployed do
      assert_raises(MissingStoredFiles::NotAllowed) { MissingStoredFiles.new.forget!([ @old ], env: { "APP_ENVIRONMENT" => "production" }) }
      assert MissingStoredFiles.allowed?(STAGING)
    end
    assert ActiveStorage::Blob.exists?(@old.id)
  end

  private

  def as_deployed
    original = Rails.env
    Rails.env = "production"
    yield
  ensure
    Rails.env = original
  end
end
