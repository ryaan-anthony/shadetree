require "test_helper"

# NTF-06: the inbox is the second way in, for a text that came while the app was down.
class CheckTextInboxJobTest < ActiveJob::TestCase
  test "a missed text arrives once, and leaves the inbox after a while" do
    with_text_gateway do |gateway|
      texted!(businesses(:one))
      gateway.texts = [ TextGateway::Received.new(id: "1-1|4", key: "k4", sender: "+12155550100", body: "On our way back", received_at: 2.hours.ago) ]
      2.times { CheckTextInboxJob.perform_now }
      assert_equal businesses(:one), IncomingText.sole.business
      assert_in_delta 2.hours.ago, IncomingText.sole.received_at, 1
      assert_empty gateway.removed
      travel 11.minutes
      CheckTextInboxJob.perform_now
      assert_equal [ "1-1|4" ], gateway.removed
      assert_equal 1, IncomingText.count
    end
  end

  test "a gateway it can't reach isn't an error, and nothing is asked without one" do
    with_text_gateway do |gateway|
      gateway.error = "open_timeout"
      assert_nothing_raised { CheckTextInboxJob.perform_now }
    end
    assert_nothing_raised { CheckTextInboxJob.perform_now }
  end
end
