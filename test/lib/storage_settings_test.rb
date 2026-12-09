require "test_helper"
require "open3"
require "storage_settings"

# ADR 0033: staging and production store files in their own Cloudflare R2 bucket, and refuse to
# start without its settings rather than write files to the container's disk.
class StorageSettingsTest < ActiveSupport::TestCase
  GOOD = { "R2_ACCOUNT_ID" => "0123456789abcdef0123456789abcdef", "R2_BUCKET" => "shadetree-staging-files",
           "R2_ACCESS_KEY_ID" => "key-id", "R2_SECRET_ACCESS_KEY" => "secret" }.freeze

  test "every setting is needed, and the account and bucket must look right" do
    assert_empty StorageSettings.problems(GOOD)
    assert_equal :r2, StorageSettings.service!(GOOD)
    assert_equal [ "R2_ACCOUNT_ID, R2_BUCKET, R2_ACCESS_KEY_ID, R2_SECRET_ACCESS_KEY are not set" ], StorageSettings.problems({})
    assert_equal [ "R2_SECRET_ACCESS_KEY is not set" ], StorageSettings.problems(GOOD.merge("R2_SECRET_ACCESS_KEY" => " "))
    assert_equal [ "R2_ACCOUNT_ID must be the Cloudflare account ID (32 lowercase hex characters)" ],
                 StorageSettings.problems(GOOD.merge("R2_ACCOUNT_ID" => "evil.example.com/x"))
    assert_equal [ "R2_BUCKET must be a bucket name (lowercase letters, digits and hyphens)" ], StorageSettings.problems(GOOD.merge("R2_BUCKET" => "My_Bucket"))
    error = assert_raises(StorageSettings::Missing) { StorageSettings.service!(GOOD.except("R2_BUCKET")) }
    assert_match "R2_BUCKET is not set. Set them in this environment's GitHub environment (docs/runbooks/operations.md, File storage)", error.message
  end

  test "the image build, which stores nothing, needs no settings" do
    assert_equal :local, StorageSettings.service!("SECRET_KEY_BASE_DUMMY" => "1")
  end

  test "production refuses to boot without them, and uses R2 through the app with them" do
    script = "puts [ ActiveStorage::Blob.service.class.name, ActiveStorage::Blob.service.bucket.name, ActiveStorage.resolve_model_to_route ].join(' ')"
    env = { "RAILS_ENV" => "production", "COVERAGE" => "false", "SECRET_KEY_BASE" => "x" * 64, "TRUSTED_PROXIES" => "192.0.2.1" }
    output, status = Open3.capture2e(env, Rails.root.join("bin/rails").to_s, "runner", script, chdir: Rails.root.to_s)
    assert_not status.success?
    assert_match "StorageSettings::Missing", output

    output, status = Open3.capture2e(env.merge(GOOD), Rails.root.join("bin/rails").to_s, "runner", script, chdir: Rails.root.to_s)
    assert status.success?, output
    assert_equal "ActiveStorage::Service::S3Service shadetree-staging-files rails_storage_proxy", output.lines.last.strip
  end
end
