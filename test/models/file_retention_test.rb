require "test_helper"

# #625: the retention policy and "Clean up the oldest 10%": photos and attachments only, file by
# file (a file goes only when every record holding it can lose it), never team profile photos or
# files on open work, through ADR 0033's 30-day purge, logged with what actually left.
class FileRetentionTest < ActiveSupport::TestCase
  include ActionMailer::TestHelper

  setup do
    @business = businesses(:one)
    as_business(@business) do
      @client = Client.create!(display_name: "Maria Lopez", contact_methods_attributes: [ { kind: "phone", value: "5550100100" } ])
      @closed_quote = Quote.create!(client: @client).tap { _1.update_columns(status: "declined") }
      @open_quote = Quote.create!(client: @client).tap { _1.update_columns(status: "sent") }
      @done_job = Job.create!(client: @client, title: "Done").tap { _1.update_columns(status: "completed") }
      @open_job = Job.create!(client: @client, title: "Open")
    end
  end

  def attach(record, size, age:, name: "file.pdf")
    files = ->(r) { r.is_a?(ServiceRequest) ? r.photos : r.attachments }
    as_business(@business) { files.(record.reload).attach(bytes_attachable(size, name)) }
    attachment = as_business(@business) { files.(record).order(:id).last }
    age!(attachment, age)
    attachment
  end

  def share(attachment, record, age:)
    as_business(@business) { record.reload.attachments.attach(attachment.blob) }
    age!(as_business(@business) { record.attachments.order(:id).last }, age)
  end

  def age!(attachment, age) = ActiveStorage::Attachment.where(id: attachment.id).update_all(created_at: age.ago)
  def attached_ids = ActiveStorage::Attachment.where(record_type: %w[Quote Job ServiceRequest]).pluck(:id)

  test "the daily run deletes files older than the policy, skipping open work and team photos" do
    old_closed = attach(@closed_quote, 100, age: 4.years)
    old_open = attach(@open_quote, 100, age: 4.years)
    new_closed = attach(@done_job, 100, age: 1.year)
    old_open_job = attach(@open_job, 100, age: 4.years)
    member = as_business(@business) { @business.business_users.find_by!(user: users(:one)) }
    member.update!(photo: Rack::Test::UploadedFile.new(file_fixture("face.jpg"), "image/jpeg"))
    ActiveStorage::Attachment.where(record_type: "BusinessUser").update_all(created_at: 5.years.ago)

    cleanup = FileRetention.run!(@business)

    assert_equal [ new_closed.id, old_open.id, old_open_job.id ].sort, attached_ids.sort
    assert_not ActiveStorage::Attachment.exists?(old_closed.id)
    assert ActiveStorage::Attachment.exists?(record_type: "BusinessUser"), "team profile photos are never deleted"
    assert_equal [ "retention", 1, 100, 1095 ], [ cleanup.kind, cleanup.files_count, cleanup.bytes, cleanup.retention_days ]
    assert_equal "Deleted 1 file older than 3 years, 100 Bytes", cleanup.summary
    pending = StoredFilePurge.find_by!(blob_id: old_closed.blob_id)
    assert_in_delta StoragePurge::DELAY.from_now, pending.purge_at, 1.minute, "the stored copy waits 30 days (ADR 0033)"
    assert_equal 300 + member.photo.blob.byte_size, storage_used(@business)

    assert_nil FileRetention.run!(@business), "nothing more to delete: nothing logged"
  end

  test "a request photo copied onto the quote and the job goes only when all three can lose it, and from all of them" do
    request = as_business(@business) { ServiceRequest.create!(client: @client, source: "phone", description: "Fence").tap { _1.update_columns(status: "quoted") } }
    photo = attach(request, 1_000, age: 4.years, name: "fence.pdf")
    share(photo, @closed_quote, age: 4.years)
    share(photo, @open_job, age: 4.years)
    assert_equal 1_000, storage_used(@business), "one file"

    assert FileRetention.preview(@business, days: 1095).empty?, "the open job still holds it: nothing claimed"
    assert FileRetention.oldest_tenth(@business).empty?
    assert_nil FileRetention.run!(@business)
    assert_equal 3, ActiveStorage::Attachment.where(blob_id: photo.blob_id).count, "no record lost it"

    as_business(@business) { @open_job.update_columns(status: "completed") }
    batch = FileRetention.preview(@business, days: 1095)
    assert_equal [ [ photo.blob_id ], 1, 1_000 ], [ batch.blob_ids, batch.files, batch.bytes ], "counted once"
    cleanup = FileRetention.run!(@business)
    assert_equal [ 1, 1_000 ], [ cleanup.files_count, cleanup.bytes ]
    assert_not ActiveStorage::Attachment.exists?(blob_id: photo.blob_id), "gone from all three together"
    assert_equal 0, storage_used(@business)
  end

  test "a file attached again recently stays until its newest holding is older than the policy" do
    file = attach(@closed_quote, 500, age: 4.years)
    share(file, @done_job, age: 1.year)
    assert FileRetention.preview(@business, days: 1095).empty?
    assert_equal [ file.blob_id ], FileRetention.preview(@business, days: 365).blob_ids
  end

  test "a shorter policy shows its impact, waits until the start of the business's day a week on and emails Owners; a longer one applies at once" do
    attach(@closed_quote, 250, age: 100.days)
    assert_equal [ 1, 250 ], FileRetention.preview(@business, days: 90).then { [ _1.files, _1.bytes ] }

    result = nil
    assert_enqueued_emails 1 do
      result = as_business(@business) { FileRetention.change!(@business, 90, by: users(:one)) }
    end
    assert_equal :waiting, result
    @business.reload
    assert_equal [ 1095, 90 ], [ @business.file_retention_days, @business.file_retention_next_days ]
    assert_equal (@business.today + 7).in_time_zone(@business.time_zone), @business.file_retention_next_at

    assert_nil FileRetention.run!(@business), "nothing goes during the wait"
    travel_to @business.file_retention_next_at + 1.minute do
      cleanup = FileRetention.run!(@business.reload)
      assert_equal 1, cleanup.files_count
      assert_equal [ 90, nil ], @business.reload.then { [ _1.file_retention_days, _1.file_retention_next_days ] }
    end

    assert_equal :now, as_business(@business) { FileRetention.change!(@business, 365, by: users(:one)) }
    assert_equal 365, @business.reload.file_retention_days
    assert_equal :unchanged, as_business(@business) { FileRetention.change!(@business, 365, by: users(:one)) }
  end

  test "choosing the current policy again cancels a shorter one waiting" do
    as_business(@business) { FileRetention.change!(@business, 30, by: users(:one)) }
    assert_equal :now, as_business(@business) { FileRetention.change!(@business, 1095, by: users(:one)) }
    assert_nil @business.reload.file_retention_next_at
    assert_raises(ArgumentError) { FileRetention.change!(@business, 45, by: users(:one)) }
  end

  test "the Owners' email says what goes and from when" do
    attach(@closed_quote, 250, age: 100.days)
    as_business(@business) { FileRetention.change!(@business, 90, by: users(:one)) }
    @business.reload
    mail = StorageMailer.with(business: @business, user: users(:one), days: 90, starts_at: @business.file_retention_next_at, files: 1, bytes: 250, by_name: "Pat").retention_shortened
    assert_match "older than 90 days", mail.subject
    assert_match "From #{I18n.l(@business.today + 7, format: "%A, %B %-d")}", mail.text_part.body.to_s
    assert_match "about 1 file (250 Bytes)", mail.text_part.body.to_s
    assert_match "never deleted", mail.html_part.body.to_s
    assert_nil StorageMailer.with(business: @business, user: users(:one), days: 30, starts_at: Time.current, files: 0, bytes: 0, by_name: nil).retention_shortened.message.to,
               "not sent once the policy changed again"
  end

  test "the oldest 10% by size, oldest first, skipping open work" do
    oldest = attach(@closed_quote, 600, age: 3.years)
    attach(@open_quote, 3_000, age: 4.years) # open: kept however old
    second = attach(@done_job, 600, age: 2.years)
    attach(@done_job, 5_000, age: 1.year)
    assert_equal 9_200, storage_used(@business)

    batch = FileRetention.oldest_tenth(@business) # 920 bytes: the oldest two closed files
    assert_equal [ oldest.blob_id, second.blob_id ], batch.blob_ids
    assert_equal [ 2, 1_200 ], [ batch.files, batch.bytes ]

    cleanup = FileRetention.delete!(@business, batch.blob_ids, kind: "cleanup", by: users(:one))
    assert_equal "Cleaned up the oldest 10%: 2 files, 1.17 KB", cleanup.summary
    assert_equal users(:one), cleanup.user
    assert_equal 8_000, storage_used(@business)
  end

  test "a confirmed file that's on open work by the time of the clean-up stays" do
    file = attach(@closed_quote, 600, age: 3.years)
    blob_ids = FileRetention.oldest_tenth(@business).blob_ids
    assert_equal [ file.blob_id ], blob_ids
    share(file, @open_job, age: 1.day)
    assert_nil FileRetention.delete!(@business, blob_ids, kind: "cleanup", by: users(:one))
    assert_equal 0, as_business(@business) { StorageCleanup.count }
    assert ActiveStorage::Attachment.exists?(file.id)
  end

  test "a clean-up that fails partway logs what it deleted" do
    first = attach(@closed_quote, 100, age: 3.years)
    second = attach(@done_job, 100, age: 3.years)
    original = FileRetention.method(:holding_ids_sql)
    calls = 0
    FileRetention.define_singleton_method(:holding_ids_sql) { |*args| (calls += 1) > 1 ? raise("storage unreachable") : original.call(*args) }
    begin
      assert_raises(RuntimeError) { FileRetention.delete!(@business, [ first.blob_id, second.blob_id ], kind: "cleanup", slice: 1) }
    ensure
      FileRetention.define_singleton_method(:holding_ids_sql, original)
    end
    cleanup = as_business(@business) { StorageCleanup.sole }
    assert_equal 1, cleanup.files_count
    assert_equal 100, storage_used(@business)
  end

  test "nothing to clean up with nothing used" do
    assert FileRetention.oldest_tenth(@business).empty?
  end

  test "signed clean-ups are for their business only" do
    token = FileRetention.sign(@business, [ 1, 2 ])
    assert_equal [ 1, 2 ], FileRetention.verified(@business, token)
    assert_nil FileRetention.verified(businesses(:two), token)
    assert_nil FileRetention.verified(@business, "tampered")
  end

  test "cleanups are the business's own" do
    as_business(@business) { StorageCleanup.create!(kind: "cleanup", files_count: 1, bytes: 1) }
    assert_equal 0, as_business(businesses(:two)) { StorageCleanup.count }
  end
end
