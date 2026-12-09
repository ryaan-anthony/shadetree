require "test_helper"

# #625: what counts toward a business's storage, kept current on attach and purge, reconciled
# daily, and the cap every record with counted files checks.
class StorageUsageTest < ActiveSupport::TestCase
  setup do
    @business = businesses(:one)
    @other = businesses(:two)
    as_business(@business) do
      @client = Client.create!(display_name: "Maria Lopez", contact_methods_attributes: [ { kind: "phone", value: "5550100100" } ])
      @job = Job.create!(client: @client, title: "Spring cleanup")
      @quote = Quote.create!(client: @client)
    end
  end

  test "uploaded files count, once each, with their resized copies; PDFs, logos and support files don't" do
    as_business(@business) do
      @quote.attachments.attach(bytes_attachable(1_000))
      @job.attachments.attach(@quote.attachments.first.blob) # copied onto the job: the same file
    end
    assert_equal 1_000, storage_used(@business)

    as_business(@business) do
      request = ServiceRequest.create!(client: @client, source: "phone", description: "Fence")
      request.photos.attach(png_attachable)
      photo = request.photos.first
      @photo_bytes = photo.blob.byte_size
      variant = photo.variant(:web).processed
      @variant_bytes = variant.image.blob.byte_size
    end
    assert_equal 1_000 + @photo_bytes + @variant_bytes, storage_used(@business), "the resized copy counts with its photo"

    as_business(@business) do
      @business.logo.attach(png_attachable("logo.png"))
      ticket = SupportTicket.open!(opened_by: users(:one), subject: "Help", body: "Please", category: "question",
                                   files: [ Rack::Test::UploadedFile.new(file_fixture("logo.png"), "image/png") ])
      assert ticket.messages.first.files.attached?
    end
    assert_equal 1_000 + @photo_bytes + @variant_bytes, StorageUsage.count(@business), "logos and support files never count"
  end

  test "team profile photos count" do
    member = as_business(@business) { @business.business_users.find_by!(user: users(:one)) }
    member.update!(photo: Rack::Test::UploadedFile.new(file_fixture("face.jpg"), "image/jpeg"))
    assert_equal member.photo.blob.byte_size, storage_used(@business)
  end

  test "letting a file go, or deleting its record, frees its space" do
    as_business(@business) { @quote.attachments.attach(bytes_attachable(2_000)) }
    assert_equal 2_000, storage_used(@business)
    as_business(@business) { @quote.reload.attachments.first.purge_later }
    assert_equal 0, storage_used(@business)

    as_business(@business) { @job.attachments.attach(bytes_attachable(500)) }
    assert_equal 500, storage_used(@business)
    as_business(@business) { @job.reload.attachments.first.destroy }
    assert_equal 0, storage_used(@business)
  end

  test "each business counts only its own files" do
    as_business(@business) { @quote.attachments.attach(bytes_attachable(1_500)) }
    other_quote = as_business(@other) { Quote.create!(client: Client.create!(display_name: "Ben", contact_methods_attributes: [ { kind: "phone", value: "5550100101" } ])) }
    as_business(@other) { other_quote.attachments.attach(bytes_attachable(700)) }
    assert_equal 1_500, storage_used(@business)
    assert_equal 700, storage_used(@other)
  end

  test "the daily reconcile corrects a count that drifted" do
    as_business(@business) { @quote.attachments.attach(bytes_attachable(1_000)) }
    Business.where(id: @business.id).update_all(storage_bytes_used: 99_999)
    Business.where(id: @other.id).update_all(storage_bytes_used: 5)
    assert_equal 2, StorageUsage.reconcile_all!
    assert_equal 1_000, storage_used(@business)
    assert_equal 0, storage_used(@other)
  end

  test "a file that doesn't fit is refused; one already stored takes no more room" do
    limit_storage!(@business, 1_200)
    as_business(@business) do
      assert @quote.attachments.attach(bytes_attachable(1_000))
      assert_not @quote.reload.attachments.attach(bytes_attachable(1_000)), "over the cap"
      assert_match "there isn't room for this", @quote.errors.full_messages.to_sentence
      @quote.reload
      assert @job.attachments.attach(@quote.attachments.first.blob), "the same file copied to the job adds nothing"
    end
    assert_equal 1_000, storage_used(@business)
    assert_equal :approaching, Entitlements.for(@business).storage_state
  end

  test "states: ok, approaching from 80%, full at the cap; unlimited is always ok" do
    limit_storage!(@business, 1_000)
    Business.where(id: @business.id).update_all(storage_bytes_used: 700)
    assert_equal :ok, Entitlements.for(@business).storage_state
    Business.where(id: @business.id).update_all(storage_bytes_used: 800)
    assert_equal :approaching, Entitlements.for(@business).storage_state
    Business.where(id: @business.id).update_all(storage_bytes_used: 1_000)
    assert_equal :full, Entitlements.for(@business).storage_state
    assert StorageUsage.full?(@business)

    limit_storage!(@business, nil)
    assert_equal :ok, Entitlements.for(@business).storage_state
    assert StorageUsage.room?(@business, adding: 10.gigabytes)
  end

  test "the trend in plain words" do
    @business.update_columns(created_at: 1.year.ago)
    limit_storage!(@business, 10.kilobytes)
    assert_equal "You're well within your space.", StorageUsage.trend(@business)

    as_business(@business) { @quote.attachments.attach(bytes_attachable(3_000)) } # 3,000 in 3 months: 1,000 a month
    assert_equal "At your pace over the last 3 months, you'll reach 10 KB in about 7 months.", StorageUsage.trend(@business)

    Business.where(id: @business.id).update_all(storage_bytes_used: 10.kilobytes)
    assert_match "You're out of space", StorageUsage.trend(@business)
    limit_storage!(@business, nil)
    assert_equal "Your plan has no limit on photos and attachments.", StorageUsage.trend(@business)
  end
end
