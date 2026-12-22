ENV["RAILS_ENV"] ||= "test"

# Coverage must start before any application code loads. Set COVERAGE=false to skip it locally.
unless ENV["COVERAGE"] == "false"
  require "simplecov"
  SimpleCov.start "rails" do
    enable_coverage :branch
  end
end

require_relative "../config/environment"
require "rails/test_help"
Dir[File.expand_path("support/**/*.rb", __dir__)].each { |file| require file }


# The Terms and Privacy Policy in force are material (LegalDocument::PAID_LAUNCH), so a person a
# test creates directly has accepted them, or the first page they open is "accept the new terms"
# (the fixtures do the same). Sign-ups through a form or Google set terms_of_service and are left
# alone, so the tests of what they record (LegalPagesTest, Users::GoogleSignInTest) see only the app.
User.before_create do
  next if terms_of_service

  self.terms_version ||= LegalDocument.terms.current.version
  self.privacy_version ||= LegalDocument.privacy.current.version
end

# Rails 8 loads routes lazily; Devise builds its user mappings when routes load. Load them up
# front so tests that sign users in before the first request don't fail intermittently.
Rails.application.reload_routes_unless_loaded

# Include Devise test helpers
class ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  # The hidden fields a public form sends (AbuseProtection, PLT-13), as if opened 10 seconds ago.
  def form_guard_params(purpose, at: 10.seconds.ago)
    { website: "", form_token: Rails.application.message_verifier("form_guard").generate(at.to_f, purpose:, expires_in: 1.day) }
  end
end

module ActiveSupport
  class TestCase
    include RefundHelpers # PAY-09
    # Run tests in parallel with specified workers
    parallelize(workers: :number_of_processors)
    # OPS-01: worker databases are copies made without rake, so add the audit log's trigger.
    parallelize_setup { |_worker| AuditEntry.install_append_only_trigger! }

    # Setup all fixtures in test/fixtures/*.yml for all tests in alphabetical order.
    fixtures :all

    # #615: tests that commit (no transaction around them) book visits and send invoices, which
    # record usage events; left behind, they'd count in later tests and block deleting a business.
    teardown { Tenancy.across_businesses(reason: "test cleanup") { UsageEvent.delete_all } unless use_transactional_tests }

    # Add more helper methods to be used by all tests here...
  end
end

# OPS-01: and for a single-process run (the trigger is idempotent).
AuditEntry.install_append_only_trigger!
