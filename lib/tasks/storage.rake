# ADR 0033: run once on staging after the move to Cloudflare R2 (the PR and
# docs/runbooks/operations.md, File storage, say when). See MissingStoredFiles.
namespace :storage do
  desc "Staging only: forget stored files from before the move to R2 (APPLY=1 to do it; lists them otherwise)"
  task forget_missing_files: :environment do
    abort "storage:forget_missing_files runs only on staging (APP_ENVIRONMENT=staging) or in development." unless MissingStoredFiles.allowed?

    finder = MissingStoredFiles.new
    blobs = finder.blobs
    puts "#{blobs.size} of #{ActiveStorage::Blob.count} stored files are from before the move (not in #{ActiveStorage::Blob.service.name} storage)."
    missing = finder.missing_since_the_move
    abort "#{missing.size} files stored since the move are missing from the bucket: check R2_BUCKET and R2_ACCOUNT_ID. Nothing changed." if missing.any?

    if ENV["APPLY"] == "1"
      detached = finder.forget!(blobs)
      puts "Forgot them: #{blobs.size} files, #{detached} attachments."
    elsif blobs.any?
      puts "Nothing changed. Run again with APPLY=1 to forget them."
    end
  end

  # #625: run once after deploy, so businesses show their use before the first daily run
  # (StorageDailyJob does it every day after that). Idempotent.
  desc "Count every business's photos and attachments again (storage use, #625)"
  task reconcile: :environment do
    corrected = StorageUsage.reconcile_all!
    puts "Storage use counted for every business; #{corrected} corrected."
  end
end
