# CLI-06: uploaded client lists are personal data. An upload left at the mapping step for
# ABANDONED_AFTER is deleted with its file; finished imports keep only their counts and the rows
# that didn't go in (their file is removed ClientImport::FILE_KEPT_FOR after they finish, ADR 0033),
# and lose those rows too once undo is no longer possible. An import whose job was lost is started again.
class PruneClientImportsJob < ApplicationJob
  queue_as :default

  ABANDONED_AFTER = 2.days

  def perform
    Tenancy.across_businesses(reason: "pruning abandoned client imports") do
      ClientImport.where(status: "mapping", updated_at: ...ABANDONED_AFTER.ago).find_each do |import|
        import.file.purge
        import.destroy!
      end
      ClientImport.where(status: %w[finished failed undone], finished_at: ...ClientImport::UNDO_WINDOW.ago).where.not(problems: []).update_all(problems: [])
      ClientImport.where(status: %w[finished failed undone], finished_at: ...ClientImport::FILE_KEPT_FOR.ago).with_attached_file.find_each do |import|
        import.file.purge_later if import.file.attached? # at once (StoragePurge), logged
      end
      # Running with no progress for an hour: its job was lost. Both jobs carry on where they stopped.
      ClientImport.where(status: %w[queued importing], updated_at: ...1.hour.ago).find_each { ClientImportJob.perform_later(_1.id, _1.business_id) }
      ClientImport.where(status: "undoing", updated_at: ...1.hour.ago).find_each { ClientImportUndoJob.perform_later(_1.id, _1.business_id) }
    end
  end
end
