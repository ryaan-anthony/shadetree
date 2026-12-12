# #625: telling a business's Owners about its photos and attachments. One email per Owner.
class StorageMailer < ApplicationMailer
  # Queued once the surrounding transaction commits, never before.
  def self.notify_owners(business, action, **)
    users = business.business_users.active.owners.includes(:user).map(&:user).reject(&:deleted?)
    ActiveRecord.after_all_transactions_commit do
      users.each { with(business:, user: _1, **).public_send(action).deliver_later }
    end
  end

  # A shorter retention policy was chosen: what it deletes, and from when. Plain values, worked
  # out when it was chosen.
  def retention_shortened
    @business, @user, @days, @starts_at, @files, @bytes, @by_name = params.values_at(:business, :user, :days, :starts_at, :files, :bytes, :by_name)
    return if @business.file_retention_next_days != @days # changed again since it was queued

    @starts_on = @starts_at.in_time_zone(@business.time_zone).to_date
    mail to: @user.email, subject: "#{@business.name} will start deleting photos and attachments older than #{FileRetention.label(@days)}"
  end
end
