require "test_helper"

# #510: two Resend presses at once send one email. Real concurrency needs real commits, so this
# test runs outside a transaction and removes what it made.
class InvitationResendConcurrencyTest < ActiveSupport::TestCase
  include ActionMailer::TestHelper

  self.use_transactional_tests = false

  setup do
    @business = businesses(:one)
    @invitation = as_business(@business) do
      Invitation.create!(email: "race@example.com", role: "technician", invited_by: users(:one), last_sent_at: 1.hour.ago)
    end
  end

  teardown { Invitation.unscoped.where(id: @invitation.id).delete_all }

  test "simultaneous resends send one email" do
    gate = Queue.new
    threads = Array.new(2) do
      Thread.new do
        ActiveRecord::Base.connection_pool.with_connection do
          Tenancy.with_business(@business) do
            invitation = Invitation.find(@invitation.id)
            gate.pop
            invitation.resend!
            :sent
          rescue Invitation::SentRecently
            :refused
          end
        end
      end
    end
    assert_enqueued_emails(1) do
      2.times { gate << true }
      assert_equal %i[refused sent], threads.map(&:value).sort
    end
  end
end
