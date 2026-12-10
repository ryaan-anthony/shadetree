require "test_helper"

# #625: storage in the operator console: each business's use (directory and business page), and
# support ticket files: their total, how long they're kept (audited) and the daily deletion.
class Ops::StorageTest < ActionDispatch::IntegrationTest
  setup { @one, @two = businesses(:one), businesses(:two) }

  def support_file!(age:)
    ticket = as_business(@one) do
      SupportTicket.open!(opened_by: users(:one), subject: "Help", body: "Please", category: "question",
                          files: [ Rack::Test::UploadedFile.new(file_fixture("logo.png"), "image/png") ])
    end
    ActiveStorage::Attachment.where(record_type: "SupportMessage").update_all(created_at: age.ago)
    ticket
  end

  test "the directory and business page show storage used, and it sorts by storage" do
    Business.where(id: @two.id).update_all(storage_bytes_used: 3.megabytes)
    as_business(@one) { StorageCleanup.create!(kind: "retention", files_count: 2, bytes: 2_048, retention_days: 365) }
    sign_in_operator
    get ops_businesses_path(sort: "storage")
    assert_select "#storage-#{@two.uid}", /3 MB stored/
    assert_select "#businesses li:first-child#business-#{@two.uid}"
    get ops_business_path(@one)
    assert_select "#usage-storage_bytes", /0 Bytes of 1 GB/
    assert_select "#storage-policy", /Keeps photos and attachments 3 years\. +Recent deletions: Deleted 2 files older than 1 year, 2 KB/
  end

  test "support files: their total, how long they're kept (audited), and the daily run deletes older ones and logs it" do
    support_file!(age: 2.years)
    assert_equal 0, StorageUsage.count(@one), "support files never count toward a business"
    sign_in_operator
    get ops_tickets_path
    assert_select "#support-files-total", /Support files: 1 file, \d/
    assert_select "#support_file_retention_days option[selected]", "1 year"

    patch ops_support_files_path, params: { support_file_retention_days: 30 }
    assert_redirected_to ops_tickets_path
    assert_equal 30, SupportFileRetention.days
    entry = AuditEntry.find_by!(action: "support_files.retention_changed")
    assert_equal "1 year to 30 days", entry.detail

    patch ops_support_files_path, params: { support_file_retention_days: 7 }
    assert_equal "Choose one of the times listed.", flash[:alert]

    assert_equal 1, SupportFileRetention.run!.first
    assert_equal 0, SupportFileRetention.totals.first
    run = AuditEntry.find_by!(action: "support_files.purged")
    assert_equal "deleted 1 file older than 30 days, #{StorageUsage.size(run.data["bytes"])}", run.detail
    assert_equal "system", run.operator_email
    assert_equal [ 0, 0 ], SupportFileRetention.run!
    assert_equal "nothing older than 30 days", AuditEntry.where(action: "support_files.purged").newest_first.first.detail, "every run is logged"
    get ops_tickets_path
    assert_select "#support-files", /Last run .*: nothing older than 30 days/m
  end

  test "non-operators can't change support file retention" do
    sign_in users(:two)
    patch ops_support_files_path, params: { support_file_retention_days: 30 }
    assert_response :not_found
    assert_equal 365, SupportFileRetention.days
  end

  test "the daily job reconciles, runs each business's policy and the support files'" do
    as_business(@one) do
      client = Client.create!(display_name: "Maria", contact_methods_attributes: [ { kind: "phone", value: "5550100100" } ])
      quote = Quote.create!(client:).tap { _1.update_columns(status: "declined") }
      quote.attachments.attach(bytes_attachable(1_000))
    end
    ActiveStorage::Attachment.where(record_type: "Quote").update_all(created_at: 4.years.ago)
    support_file!(age: 2.years)
    Business.where(id: @two.id).update_all(storage_bytes_used: 77)

    StorageDailyJob.perform_now

    assert_equal 0, @one.reload.storage_bytes_used
    assert_equal 0, @two.reload.storage_bytes_used
    assert_equal 1, as_business(@one) { StorageCleanup.count }
    assert_not ActiveStorage::Attachment.exists?(record_type: %w[Quote SupportMessage])
  end
end
