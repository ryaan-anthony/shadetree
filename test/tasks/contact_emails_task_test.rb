require "test_helper"
require "rake"

# #673: after deploy, emails saved before confirmation existed are confirmed (the owner's own) or
# get their link; running it again sends nothing more.
class ContactEmailsTaskTest < ActiveSupport::TestCase
  include ActionMailer::TestHelper

  setup { Rails.application.load_tasks unless Rake::Task.task_defined?("contact_emails:request_confirmation") }

  test "the owner's own email is confirmed; others get a link; confirmed ones are skipped" do
    businesses(:one).update_columns(email: users(:one).email, confirmed_email: nil)
    businesses(:two).update_columns(email: "office@two.example", confirmed_email: nil)
    output = nil
    assert_enqueued_emails(1) { output = capture_io { Rake::Task["contact_emails:request_confirmation"].execute }.first }
    assert_equal "confirmed: 1, sent: 1", output.strip
    assert businesses(:one).reload.email_confirmed?
    assert_not businesses(:two).reload.email_confirmed?

    businesses(:two).confirm_email!
    assert_equal "Nothing to confirm.", capture_io { Rake::Task["contact_emails:request_confirmation"].execute }.first.strip
  end
end
