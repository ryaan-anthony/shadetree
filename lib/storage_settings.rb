# Stored files in production and staging go to the environment's own Cloudflare R2 bucket
# (config/storage.yml, ADR 0033). The container's disk is read-only and gone at the next deploy, so
# a release without its R2 settings must not start at all: Kamal then never sends it traffic and
# the running release keeps serving. Checked once at boot (config/environments/production.rb).
module StorageSettings
  REQUIRED = %w[R2_ACCOUNT_ID R2_BUCKET R2_ACCESS_KEY_ID R2_SECRET_ACCESS_KEY].freeze
  ACCOUNT_ID = /\A[0-9a-f]{32}\z/
  BUCKET = /\A[a-z0-9][a-z0-9-]{1,61}[a-z0-9]\z/

  class Missing < StandardError; end

  # The problems with the settings, as sentences; empty when they're all right.
  def self.problems(env = ENV)
    missing = REQUIRED.select { env[_1].to_s.strip.empty? }
    problems = []
    problems << "#{missing.join(", ")} #{missing.one? ? "is" : "are"} not set" if missing.any?
    problems << "R2_ACCOUNT_ID must be the Cloudflare account ID (32 lowercase hex characters)" if env["R2_ACCOUNT_ID"].present? && !env["R2_ACCOUNT_ID"].match?(ACCOUNT_ID)
    problems << "R2_BUCKET must be a bucket name (lowercase letters, digits and hyphens)" if env["R2_BUCKET"].present? && !env["R2_BUCKET"].match?(BUCKET)
    problems
  end

  # The Active Storage service for a deployed environment: :r2, or Missing with what to fix. The
  # image build (SECRET_KEY_BASE_DUMMY, for assets:precompile) has no settings and stores nothing,
  # so it gets the disk service; a running app never has SECRET_KEY_BASE_DUMMY.
  def self.service!(env = ENV)
    return :local if env["SECRET_KEY_BASE_DUMMY"].present?

    problems = self.problems(env)
    return :r2 if problems.empty?

    raise Missing, "Stored files go to Cloudflare R2 in staging and production, and #{problems.join("; ")}. " \
                   "Set them in this environment's GitHub environment (docs/runbooks/operations.md, File storage) and deploy again."
  end
end
