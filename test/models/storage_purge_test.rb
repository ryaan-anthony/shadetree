require "test_helper"

# ADR 0033: a file someone deletes is let go of at once and purged from storage 30 days later;
# erasure, business deletion and files with their own schedule go at once. Every purge is logged.
class StoragePurgeTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include StorageLogHelpers
  include InboundEmailHelpers

  setup do
    @business = businesses(:one)
    @client = as_business(@business) { Client.create!(display_name: "Ana Ruiz", contact_methods_attributes: [ { kind: "phone", value: "5550100100" } ]) }
  end

  def png = Rack::Test::UploadedFile.new(file_fixture("logo.png"), "image/png")
  def stored?(blob) = ActiveStorage::Blob.exists?(blob.id) && blob.service.exist?(blob.key)

  def assert_waits_30_days(blob, record: nil)
    pending = StoredFilePurge.find_by!(blob_id: blob.id)
    assert_in_delta 30.days.from_now, pending.purge_at, 5.seconds
    assert_equal @business.id, pending.business_id
    assert_equal record.then { [ _1.class.name, _1.id ] }, [ pending.record_type, pending.record_id ] if record
    assert stored?(blob), "the stored copy stays meanwhile"
    assert_no_enqueued_jobs(only: [ StoragePurgeJob, ActiveStorage::PurgeJob ])
  end

  test "a deleted attachment goes at once but its file waits 30 days" do
    quote = as_business(@business) { Quote.create!(client: @client).tap { _1.attach_files([ png ]); _1.save! } }
    attachment = as_business(@business) { quote.attachments_attachments.first }

    as_business(@business) { attachment.purge_later }

    assert_not as_business(@business) { quote.reload.attachments.attached? }
    assert_waits_30_days(attachment.blob, record: quote)
  end

  test "a deleted record's files wait 30 days too" do
    job = as_business(@business) { Job.create!(client: @client, title: "Fence").tap { _1.attachments.attach(png) } }
    blob = as_business(@business) { job.attachments.first.blob }

    as_business(@business) { job.destroy! }

    assert_waits_30_days(blob, record: job)
  end

  test "a replaced or removed logo waits 30 days" do
    as_business(@business) { @business.update!(logo: png) }
    first = @business.logo.blob
    as_business(@business) { @business.update!(logo: png) }
    assert_waits_30_days(first, record: @business)

    second = @business.reload.logo.blob
    as_business(@business) { @business.update!(remove_logo: "1") }
    assert_waits_30_days(second, record: @business)
  end

  test "the daily run purges files 30 days on, with their resized copies, and keeps one attached again" do
    job = as_business(@business) { Job.create!(client: @client, title: "Fence").tap { _1.attachments.attach(png, png) } }
    deleted, restored = as_business(@business) { job.attachments.attachments.to_a }
    variant = as_business(@business) { deleted.variant(resize_to_limit: [ 10, 10 ]).processed }
    variant_blob = variant.image.blob
    as_business(@business) { [ deleted, restored ].each(&:purge_later) }
    as_business(@business) { job.reload.attachments.attach(restored.blob) } # undone: attached again

    travel(29.days) { PurgeStoredFilesJob.perform_now }
    assert stored?(deleted.blob), "not yet"

    log = travel(31.days) { capture_storage_log { PurgeStoredFilesJob.perform_now } }
    assert_not stored?(deleted.blob)
    assert_not stored?(variant_blob), "its resized copy goes with it"
    assert stored?(restored.blob), "a file attached again stays"
    assert_empty StoredFilePurge.all
    assert_match "[storage] purged file #{deleted.blob.id}", log
    assert_match "[storage] kept file #{restored.blob.id}: it's in use again", log
    assert_match "purge run: 1 files purged", log
    assert_no_match(/logo\.png/, log, "file names can name a client: never logged")
  end

  test "a file the daily run can't purge is reported and tried again the next day" do
    job = as_business(@business) { Job.create!(client: @client, title: "Fence").tap { _1.attachments.attach(png) } }
    attachment = as_business(@business) { job.attachments.first }
    as_business(@business) { attachment.purge_later }
    reported = []
    subscriber = Object.new.tap { |sub| sub.define_singleton_method(:report) { |error, **| reported << error } }
    Rails.error.subscribe(subscriber)
    StoragePurge.singleton_class.alias_method(:original_purge!, :purge!)
    StoragePurge.define_singleton_method(:purge!) { |*, **| raise "storage down" }

    travel(31.days) { PurgeStoredFilesJob.perform_now }

    assert_equal [ "storage down" ], reported.map(&:message)
    assert StoredFilePurge.exists?(blob_id: attachment.blob_id), "still waiting"
  ensure
    Rails.error.unsubscribe(subscriber) if subscriber
    StoragePurge.singleton_class.alias_method(:purge!, :original_purge!) if StoragePurge.respond_to?(:original_purge!)
  end

  test "data exports, client imports and support email have their own schedule: purged at once when they end" do
    export = as_business(@business) do
      DataExport.create!(kind: "full", status: "ready", expires_at: 1.day.from_now, requested_by: users(:one),
                         files: [ { io: StringIO.new("PK"), filename: "x.zip", content_type: "application/zip", key: StoragePurge.key(:exports) } ])
    end
    export_blob = export.files.first.blob
    inbound = ActionMailbox::InboundEmail.create_and_extract_message_id!(raw_email, envelope_to: "support@getshadetree.com")
    email_blob = inbound.raw_email.blob
    assert email_blob.key.start_with?("inbound-emails/"), "support email is stored under the prefix the bucket's lifecycle rule covers"

    log = capture_storage_log do
      perform_enqueued_jobs(only: StoragePurgeJob) do
        as_business(@business) { export.expire! }
        inbound.destroy!
      end
    end

    [ export_blob, email_blob ].each { assert_not stored?(_1) }
    assert_empty StoredFilePurge.all
    assert_match "[storage] purged file #{export_blob.id} (2 Bytes): data export expired", log
    assert_match "[storage] purged file #{email_blob.id}", log
    assert_match "support email incinerated", log
  end

  test "a data export's zip is stored under the exports prefix" do
    gateway_free = as_business(@business) { DataExport.create!(kind: "full", status: "building", requested_by: users(:one)) }
    as_business(@business) { gateway_free.build! }
    assert as_business(@business) { gateway_free.reload.files.all? { _1.blob.key.start_with?("exports/") } }
  end

  test "deleting a business purges the files it deleted in the past 30 days too" do
    job = as_business(@business) { Job.create!(client: @client, title: "Fence").tap { _1.attachments.attach(png) } }
    attachment = as_business(@business) { job.attachments.first }
    as_business(@business) { attachment.purge_later }
    other = as_business(businesses(:two)) do
      Job.create!(client: Client.create!(display_name: "Other", contact_methods_attributes: [ { kind: "phone", value: "5550100200" } ]), title: "Other").tap { _1.attachments.attach(png) }.attachments.first
    end
    as_business(businesses(:two)) { other.purge_later }

    attached = as_business(@business) { Job.create!(client: @client, title: "Gate").tap { _1.attachments.attach(png) }.attachments.first.blob }

    blob_ids = BusinessDeletion.run!(@business)
    assert_includes blob_ids, attachment.blob_id
    assert_includes blob_ids, attached.id
    assert_not_includes blob_ids, other.blob_id, "another business's files are untouched"
    [ attachment.blob_id, attached.id ].each do |id|
      pending = StoredFilePurge.find_by!(blob_id: id)
      assert_nil pending.business_id
      assert pending.purge_at <= Time.current, "due now: the daily run is the safety net"
    end
    BusinessDeletion.purge_blobs(blob_ids)

    assert_not stored?(attachment.blob)
    assert_not stored?(attached)
    assert stored?(other.blob)
    assert_equal businesses(:two).id, StoredFilePurge.find_by!(blob_id: other.blob_id).business_id
  end

  test "a business deletion's purge that fails is tried again by the daily run" do
    attached = as_business(@business) { Job.create!(client: @client, title: "Gate").tap { _1.attachments.attach(png) }.attachments.first.blob }
    blob_ids = BusinessDeletion.run!(@business)
    StoragePurge.singleton_class.alias_method(:original_purge!, :purge!)
    StoragePurge.define_singleton_method(:purge!) { |*, **| raise "storage down" }
    BusinessDeletion.purge_blobs(blob_ids)
    StoragePurge.singleton_class.alias_method(:purge!, :original_purge!)
    assert stored?(attached), "R2 was down"

    PurgeStoredFilesJob.perform_now

    assert_not stored?(attached)
    assert_empty StoredFilePurge.where(blob_id: attached.id)
  ensure
    StoragePurge.singleton_class.alias_method(:purge!, :original_purge!) if StoragePurge.respond_to?(:original_purge!)
  end

  test "a purge done at once leaves a due row, and its job tries again while R2 can't be reached" do
    blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("x"), filename: "x.txt")
    StoragePurge.immediately(reason: "client erased") { blob.purge_later }
    assert StoredFilePurge.where(blob_id: blob.id, purge_at: ..Time.current).exists?, "the daily run is the safety net"

    StoragePurge.singleton_class.alias_method(:original_purge!, :purge!)
    StoragePurge.define_singleton_method(:purge!) { |*, **| raise Seahorse::Client::NetworkingError.new(StandardError.new("R2 down")) }
    clear_enqueued_jobs
    StoragePurgeJob.perform_now(blob, "client erased")
    assert_enqueued_with(job: StoragePurgeJob, args: [ blob, "client erased" ]) # a retry, with backoff
  ensure
    StoragePurge.singleton_class.alias_method(:purge!, :original_purge!) if StoragePurge.respond_to?(:original_purge!)
  end

  test "Active Storage's own purge job is never used: every purge goes through StoragePurge" do
    blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("x"), filename: "x.txt")
    StoragePurge.immediately(reason: "test") { blob.purge_later }
    assert_enqueued_with(job: StoragePurgeJob, args: [ blob, "test" ])
    assert_no_enqueued_jobs(only: ActiveStorage::PurgeJob)
  end
end
