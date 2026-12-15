require "test_helper"

# #625: Settings → Storage: the space used and the trend, the retention policy with its confirm
# and wait, and "Clean up the oldest 10%" with its confirm. Owners and Admins only, each
# business's own.
class Admin::StorageTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper

  setup do
    @business = businesses(:one)
    @owner = users(:one)
    sign_in @owner
    post switch_admin_business_path, params: { business: @business.uid }
    as_business(@business) do
      client = Client.create!(display_name: "Maria Lopez", contact_methods_attributes: [ { kind: "phone", value: "5550100100" } ])
      @quote = Quote.create!(client:).tap { _1.update_columns(status: "declined") }
    end
  end

  def confirmed_files = css_select("#confirm-cleanup input[name=files]").first["value"]

  def attach_old(size, age:)
    as_business(@business) { @quote.reload.attachments.attach(bytes_attachable(size)) }
    ActiveStorage::Attachment.where(record_type: "Quote", record_id: @quote.id).order(:id).last.then { _1.update_columns(created_at: age.ago) }
  end

  test "the page shows use against the plan, the trend, the policy, export and clean-up; it's under Plan and data" do
    limit_storage!(@business, 1.gigabyte)
    attach_old(1_000, age: 1.day)
    get admin_storage_path
    assert_response :success
    assert_select "#settings-nav a[aria-current=page], #settings-nav [aria-current]", /Storage|Plan and data/
    assert_select "#storage-used", /1000 Bytes\s+of 1 GB used/
    assert_select "progress#storage-meter[max=?][value=?]", 1.gigabyte.to_s, "1000"
    assert_select "#storage-trend", /too early to tell your pace/
    assert_select "select#file_retention_days option[selected]", "3 years"
    assert_select "#storage-export a[href=?]", admin_data_exports_path
    assert_select "a#cleanup-link[href=?]", cleanup_admin_storage_path
    assert_select "#storage-history", /Nothing deleted yet/
  end

  test "Owners and Admins only" do
    sign_out :user
    assert_permission_matrix(owner: true, admin: true, technician: false) { get admin_storage_path }
  end

  test "a shorter policy asks to confirm with its impact, then waits 7 days and emails Owners" do
    attach_old(2_000, age: 200.days)
    patch admin_storage_path, params: { file_retention_days: 180 }
    assert_response :success
    assert_select "#policy-impact", /deletes 1 file, freeing 1.95 KB/
    assert_select "form[action=?] input[name=confirmed][value='1']", admin_storage_path
    assert_select "#confirm-policy a[href=?]", admin_data_exports_path
    assert_equal 1095, @business.reload.file_retention_days
    assert_nil @business.file_retention_next_days

    assert_enqueued_emails 1 do
      patch admin_storage_path, params: { file_retention_days: 180, confirmed: "1" }
    end
    assert_redirected_to admin_storage_path
    assert_match "older than 6 months will be deleted. Owners have been emailed.", flash[:notice]
    assert_no_match(/<time/, flash[:notice], "a date, not markup (#706)")
    assert_equal [ 1095, 180 ], @business.reload.then { [ _1.file_retention_days, _1.file_retention_next_days ] }
    assert ActiveStorage::Attachment.exists?(record_type: "Quote"), "nothing deleted yet"

    follow_redirect!
    assert_select "#retention-waiting", /files older than 6 months will be deleted/
    assert_select "select#file_retention_days option[selected]", "6 months"

    patch admin_storage_path, params: { file_retention_days: 1095 } # cancels
    assert_equal "Photos and attachments are now kept for 3 years.", flash[:notice]
    assert_nil @business.reload.file_retention_next_days
  end

  test "an unknown policy is refused" do
    patch admin_storage_path, params: { file_retention_days: 45 }
    assert_redirected_to admin_storage_path
    assert_equal "Choose one of the times listed.", flash[:alert]
  end

  test "Clean up the oldest 10%: a confirm page with how many and how much, then it's deleted and logged" do
    attach_old(5_000, age: 2.years)
    attach_old(40_000, age: 1.day)
    get cleanup_admin_storage_path
    assert_select "#cleanup-impact", /deletes your oldest 1 file, freeing 4.88 KB/
    assert_select "#confirm-cleanup", /can't be undone/
    assert_select "#confirm-cleanup a[href=?]", admin_data_exports_path

    post cleanup_admin_storage_path, params: { files: confirmed_files }
    assert_redirected_to admin_storage_path
    assert_equal "Cleaned up the oldest 10%: 1 file, 4.88 KB.", flash[:notice]
    assert_equal 40_000, @business.reload.storage_bytes_used
    follow_redirect!
    assert_select "#storage-history li", /Cleaned up the oldest 10%: 1 file, 4.88 KB/
    assert_select "#storage-history li", /by John Doe/
  end

  test "nothing to clean up; a clean-up that wasn't confirmed here deletes nothing" do
    get cleanup_admin_storage_path
    assert_select "#cleanup-impact", /nothing to clean up/
    assert_select "#confirm-cleanup form", 0

    attach_old(5_000, age: 2.years)
    post cleanup_admin_storage_path, params: { files: "made-up" }
    assert_redirected_to cleanup_admin_storage_path
    assert_match "out of date", flash[:alert]
    other_token = FileRetention.sign(businesses(:two), ActiveStorage::Attachment.where(record_type: "Quote").pluck(:blob_id))
    post cleanup_admin_storage_path, params: { files: other_token }
    assert_redirected_to cleanup_admin_storage_path, "signed for another business"
    assert ActiveStorage::Attachment.exists?(record_type: "Quote")
  end

  test "the clean-up deletes exactly the files it showed" do
    attach_old(5_000, age: 2.years)
    get cleanup_admin_storage_path
    files = confirmed_files
    attach_old(1_000, age: 3.years) # older, added after the confirm page
    post cleanup_admin_storage_path, params: { files: }
    assert_equal "Cleaned up the oldest 10%: 1 file, 4.88 KB.", flash[:notice]
    assert_equal [ 1_000 ], ActiveStorage::Attachment.where(record_type: "Quote").map { _1.blob.byte_size }
  end

  test "a technician can't clean up or change the policy" do
    sign_in member_with_role(:technician)
    post switch_admin_business_path, params: { business: @business.uid }
    attach_old(5_000, age: 2.years)
    post cleanup_admin_storage_path
    assert_includes [ 403, 404 ], response.status
    patch admin_storage_path, params: { file_retention_days: 30, confirmed: "1" }
    assert_includes [ 403, 404 ], response.status
    assert_equal 1095, @business.reload.file_retention_days
    assert ActiveStorage::Attachment.exists?(record_type: "Quote")
  end

  test "each business sees and cleans up only its own files" do
    other = businesses(:two)
    as_business(other) { StorageCleanup.create!(kind: "cleanup", files_count: 9, bytes: 9) }
    other_quote = as_business(other) do
      Quote.create!(client: Client.create!(display_name: "Ben", contact_methods_attributes: [ { kind: "phone", value: "5550100101" } ]))
           .tap { _1.update_columns(status: "declined") }
    end
    as_business(other) { other_quote.attachments.attach(bytes_attachable(9_000)) }
    attach_old(1_000, age: 1.year)

    get admin_storage_path
    assert_select "#storage-history li", 0
    get cleanup_admin_storage_path
    post cleanup_admin_storage_path, params: { files: confirmed_files }
    assert_equal 9_000, other.reload.storage_bytes_used
    assert as_business(other) { other_quote.reload.attachments.attached? }
    assert_not_found_across_businesses { delete admin_quote_attachment_path(other_quote, as_business(other) { other_quote.attachments.first.id }) }
  end

  test "the sidebar meter shows storage from 80%, and Plan shows it with a warning before a smaller plan" do
    limit_storage!(@business, 1_000)
    get admin_storage_path
    assert_select "#quota-storage", 0
    Business.where(id: @business.id).update_all(storage_bytes_used: 850)
    get admin_storage_path
    assert_select "#quota-storage", /850 Bytes of 1000 Bytes/
    assert_select "#quota-storage .quota-state", "Nearly full"
    assert_select "#quota-storage-link[href=?]", admin_storage_path

    @business.update!(plan: plans(:pro), plan_overrides: {})
    Business.where(id: @business.id).update_all(storage_bytes_used: 2.gigabytes)
    get admin_plan_path
    assert_select "#limit-storage_bytes", /2 GB of 50 GB/
    assert_select "#choose-free #downgrade-free #storage-downgrade-free", /Free includes 1 GB; you use 2 GB\. If you move to it, nothing is deleted/
  end
end
