require "test_helper"

# NTF-06: a STOP that arrives while the next text is being chosen. Two connections, so no
# transaction around the test.
class TextOptOutRaceTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  setup { @business = businesses(:one) }
  teardown do # nothing rolls back here
    TextMessage.across do
      [ TextMessage, TextConsent, Visit, Job, DocumentSequence, PlatformSetting ].each { _1.unscoped.delete_all }
      Client.where(display_name: "Texts 2155550100").destroy_all
    end
    @business.update!(plan_overrides: {}, text_any_time: false)
    TextOptOut.delete_all
  end

  test "once a STOP is saved, nothing more is chosen for that number" do
    with_text_gateway do |gateway|
      text = queue_text(@business)
      stopping = nil
      finished = false
      original = TextMessage.instance_method(:refusal)
      TextMessage.define_method(:refusal) do
        original.bind_call(self).tap do |reason|
          next if reason || stopping || !persisted?

          # The sender has just been told this text may go.
          stopping = Thread.new { ActiveRecord::Base.connection_pool.with_connection { TextOptOut.stop!("2155550100", keyword: "STOP") } && (finished = true) }
          sleep 0.3
          raise "the STOP didn't wait for the sender" if finished
        end
      end
      TextSender.send_next
      stopping.join
      assert_equal 1, gateway.sent.size, "chosen before the STOP was saved"
      assert_equal [ "sent", nil ], outcome(text)
      assert_equal "stopped", queue_text(@business).reason
    ensure
      TextMessage.define_method(:refusal, original) if original
    end
  end
end
