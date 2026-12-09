# ADR 0033: run once on staging after the move to Cloudflare R2 (the PR and
# docs/runbooks/operations.md, File storage, say when). See MissingStoredFiles.
namespace :storage do
  desc "Staging only: forget stored files that aren't in storage (APPLY=1 to do it; lists them otherwise)"
  task forget_missing_files: :environment do
    abort "storage:forget_missing_files runs only on staging (APP_ENVIRONMENT=staging) or in development." unless MissingStoredFiles.allowed?

    finder = MissingStoredFiles.new
    blobs = finder.blobs
    puts "#{blobs.size} of #{ActiveStorage::Blob.count} stored files are not in #{ActiveStorage::Blob.service.name} storage."
    if ENV["APPLY"] == "1"
      detached = finder.forget!(blobs)
      puts "Forgot them: #{blobs.size} files, #{detached} attachments."
    elsif blobs.any?
      puts "Nothing changed. Run again with APPLY=1 to forget them."
    end
  end
end
