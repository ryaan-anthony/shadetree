require "test_helper"

# #625: the retention policy and "Clean up the oldest 10%": photos and attachments only, never
# team profile photos or files on open work, through ADR 0033's 30-day purge, logged.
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
    as_business(@business) { record.reload.attachments.attach(bytes_attachable(size, name)) }
    attachment = as_business(@business) { record.attachments.order(:id).last }
    ActiveStorage::Attachment.where(id: attachment.id).update_all(created_at: age.ago)
    attachment
  end

  def attached_ids = ActiveStorage::Attachment.where(record_type: %w[Quote Job]).pluck(:id)

  test "the daily run deletes files older than the policy, skipping open work and team photos" do
    old_closed = attach(@closed_quote, 100, age: 4.years)
    old_open = attach(@open_quote, 100, age: 4.years)
    new_closed = attach(@done_job, 100, age: 1.year)
    old_open_job = attach(@open_job, 100, age: 4.years)
    member = as_business(@business) { @business.business_users.find_by!(user: users(:one)) }
    member.update!(photo: Rack::Test::UploadedFile.new(file_fixture("face.jpg"), "image/jpeg"))
    ActiveStorage::Attachment.where(record_type: "BusinessUser").update_all(created_at: 5.years.ago)

    cleanup = as_business(@business) { FileRetention.run!(@business) }

    assert_equal [ new_closed.id, old_open.id, old_open_job.id ].sort, attached_ids.sort
    assert_not ActiveStorage::Attachment.exists?(old_closed.id)
    assert ActiveStorage::Attachment.exists?(record_type: "BusinessUser"), "team profile photos are never deleted"
    assert_equal [ "retention", 1, 100, 1095 ], [ cleanup.kind, cleanup.files_count, cleanup.bytes, cleanup.retention_days ]
    assert_equal "Deleted 1 file older than 3 years, 100 Bytes", cleanup.summary
    pending = StoredFilePurge.find_by!(blob_id: old_closed.blob_id)
    assert_in_delta StoragePurge::DELAY.from_now, pending.purge_at, 1.minute, "the stored copy waits 30 days (ADR 0033)"
    assert_equal 300 + member.photo.blob.byte_size, storage_used(@business)

    assert_nil as_business(@business) { FileRetention.run!(@business) }, "nothing more to delete: nothing logged"
  end

  test "a shorter policy shows its impact, waits 7 days and emails Owners; a longer one applies at once" do
    attach(@closed_quote, 250, age: 100.days)
    assert_equal [ 1, 250 ], FileRetention.preview(@business, days: 90).then { [ _1.files, _1.bytes ] }

    result = nil
    assert_enqueued_emails 1 do
      result = as_business(@business) { FileRetention.change!(@business, 90, by: users(:one)) }
    end
    assert_equal :waiting, result
    @business.reload
    assert_equal [ 1095, 90 ], [ @business.file_retention_days, @business.file_retention_next_days ]
    assert_in_delta 7.days.from_now, @business.file_retention_next_at, 1.minute

    assert_nil as_business(@business) { FileRetention.run!(@business) }, "nothing goes during the wait"
    travel 7.days + 1.hour do
      cleanup = as_business(@business) { FileRetention.run!(@business.reload) }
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
    assert_equal [ oldest.id, second.id ], batch.attachment_ids
    assert_equal [ 2, 1_200 ], [ batch.files, batch.bytes ]

    cleanup = FileRetention.delete!(@business, batch, kind: "cleanup", by: users(:one))
    assert_equal "Cleaned up the oldest 10%: 2 files, 1.17 KB", cleanup.summary
    assert_equal users(:one), cleanup.user
    assert_equal 8_000, storage_used(@business)
  end

  test "nothing to clean up with nothing used" do
    assert FileRetention.oldest_tenth(@business).empty?
  end

  test "cleanups are the business's own" do
    as_business(@business) { StorageCleanup.create!(kind: "cleanup", files_count: 1, bytes: 1) }
    assert_equal 0, as_business(businesses(:two)) { StorageCleanup.count }
  end
end
