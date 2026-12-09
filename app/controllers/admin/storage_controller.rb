# Settings → Storage (#625): photos and attachments against the plan's space, where that's
# heading, the retention policy, and "Clean up the oldest 10%". Owners and Admins (the
# business-settings permission).
class Admin::StorageController < Admin::BaseController
  # OPS-03: what support may do while viewing as a member
  impersonation :read_only
  requires_permission :business_settings

  def show
    @business = current_business
    @entitlements = Entitlements.for(@business)
    @cleanups = StorageCleanup.newest_first.includes(:user).limit(10)
  end

  # The retention policy. A shorter one shows what it deletes and asks to confirm first.
  def update
    days = params[:file_retention_days].to_i
    return redirect_to(admin_storage_path, alert: "Choose one of the times listed.") unless FileRetention::OPTIONS.key?(days)

    business = current_business
    if days < business.file_retention_days && params[:confirmed] != "1"
      @days = days
      @batch = FileRetention.preview(business, days:)
      return render :confirm_policy
    end

    notice = case FileRetention.change!(business, days, by: current_user)
    when :now then "Photos and attachments are now kept for #{FileRetention.label(days)}."
    when :waiting
      "From #{helpers.local_date(business.reload.file_retention_next_at)}, photos and attachments older than #{FileRetention.label(days)} will be deleted. Owners have been emailed."
    else "Nothing changed."
    end
    redirect_to admin_storage_path, notice:
  end

  # "Clean up the oldest 10%": what it would delete, to confirm.
  def cleanup
    @batch = FileRetention.oldest_tenth(current_business)
  end

  def clean_up
    batch = FileRetention.oldest_tenth(current_business)
    return redirect_to(admin_storage_path, notice: "There's nothing to clean up: files on open work and team photos are kept.") if batch.empty?

    cleanup = FileRetention.delete!(current_business, batch, kind: "cleanup", by: current_user)
    redirect_to admin_storage_path, notice: "#{cleanup.summary}."
  end
end
