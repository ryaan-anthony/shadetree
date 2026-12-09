require "test_helper"

# ADR 0033: on staging, records from before the move to R2 name files that stayed on the old
# disk; a one-off task forgets them so pages don't show broken images. Never in production.
class MissingStoredFilesTest < ActiveSupport::TestCase
  setup do
    @business = businesses(:one)
    @client = as_business(@business) { Client.create!(display_name: "Ana Ruiz", contact_methods_attributes: [ { kind: "phone", value: "5550100100" } ]) }
    png = Rack::Test::UploadedFile.new(file_fixture("logo.png"), "image/png")
    @job = as_business(@business) { Job.create!(client: @client, title: "Fence").tap { _1.attachments.attach(png, png) } }
    @lost, @kept = as_business(@business) { @job.attachments.attachments.map(&:blob) }
    @variant = as_business(@business) { @job.attachments.attachments.find { _1.blob == @lost }.variant(resize_to_limit: [ 10, 10 ]).processed }
    @lost.service.delete(@lost.key) # as on staging: the file stayed on the old volume
    @lost.service.delete(@variant.image.blob.key)
  end

  test "finds the files that aren't in storage and forgets them, with their resized copies; the rest stay" do
    finder = MissingStoredFiles.new
    missing = finder.blobs
    assert_equal [ @lost.id, @variant.image.blob.id ].sort, missing.map(&:id).sort

    assert_equal 1, finder.forget!(missing, env: { "APP_ENVIRONMENT" => "staging" })

    assert_equal [ @kept ], as_business(@business) { @job.reload.attachments.map(&:blob) }
    assert_not ActiveStorage::Blob.exists?(@lost.id)
    assert_not ActiveStorage::VariantRecord.exists?(blob_id: @lost.id)
    assert @kept.service.exist?(@kept.key)
    assert_empty finder.blobs
  end

  test "never in production" do
    as_deployed do
      assert_raises(MissingStoredFiles::NotAllowed) { MissingStoredFiles.new.forget!([ @lost ], env: { "APP_ENVIRONMENT" => "production" }) }
      assert MissingStoredFiles.allowed?({ "APP_ENVIRONMENT" => "staging" })
    end
    assert ActiveStorage::Blob.exists?(@lost.id)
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
