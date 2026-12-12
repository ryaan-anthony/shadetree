# #625: one deletion of a business's photos and attachments (FileRetention): the daily retention
# run, or "Clean up the oldest 10%" and who asked. Shown on Settings → Storage and in the ops
# console.
class StorageCleanup < ApplicationRecord
  include BusinessOwned

  KINDS = %w[retention cleanup].freeze

  belongs_to :user, optional: true

  validates :kind, inclusion: { in: KINDS }

  scope :newest_first, -> { order(created_at: :desc, id: :desc) }

  # "Deleted 214 photos and files older than 1 year, 2.3 GB"
  def summary
    files = "file".pluralize(files_count)
    size = StorageUsage.size(bytes)
    if kind == "retention"
      "Deleted #{files_count} #{files} older than #{FileRetention.label(retention_days)}, #{size}"
    else
      "Cleaned up the oldest #{FileRetention::CLEANUP_SHARE}%: #{files_count} #{files}, #{size}"
    end
  end
end
