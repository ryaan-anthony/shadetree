require "test_helper"

# NTF-06: what an incoming text is, who it's for, and STOP, START and HELP.
class IncomingTextTest < ActiveSupport::TestCase
  NUMBER = "2155550100"

  setup { @one, @two = businesses(:one), businesses(:two) }

  def receive(body, sender: "+1#{NUMBER}", **) = IncomingText.receive(sender:, body:, **)
  def answers = TextMessage.across { TextMessage.where(kind: TextMessage::AUTOMATIC).order(:id).pluck(:kind) }

  test "each opt-out word stops every business, in any case and with stray punctuation" do
    with_text_gateway do
      [ "STOP", "stop", "Stop.", " \"STOP\" ", "StopAll", "STOP ALL", "quit", "End!", "revoke", "OPT OUT", "opt-out", "cancel", "Unsubscribe", "please stop texting me", "STOP PLEASE" ].each_with_index do |word, index|
        number = "21555502#{index.to_s.rjust(2, "0")}"
        texted!(@one, number:)
        waiting = queue_text(@two, to: number)
        assert_equal "command", receive(word, sender: number).status, word
        assert_equal [ "not_sent", "stopped" ], outcome(waiting), word
        assert_equal "stopped", queue_text(@one, to: number).reason, word
      end
    end
  end

  test "words inside a sentence aren't an opt-out" do
    texted!(@one)
    [ "Can you cancel my Tuesday visit?", "Stop by any time", "the end of the driveway", "I need help with the gate", "" ].each do |body|
      assert_equal "received", receive(body).status, body
    end
    assert_not TextOptOut.stopped?(NUMBER)
  end

  test "STOP is confirmed once, START undoes it, and only the client can" do
    with_text_gateway do
      texted!(@one)
      receive("STOP")
      assert_equal [ "stop_confirmation" ], answers
      travel 2.hours
      receive("stop")
      assert_equal [ "stop_confirmation" ], answers, "stopped already"
      receive("START")
      assert_equal %w[stop_confirmation start_confirmation], answers
      assert queue_text.queued?
    end
  end

  test "nobody gets the same automatic answer more than once an hour, and a STOP is always confirmed" do
    with_text_gateway do
      texted!(@one)
      3.times { |n| receive("HELP" + "!" * n) }
      receive("STOP")
      assert_equal %w[help stop_confirmation], answers
      3.times { receive("START") && receive("STOP") } # two robots
      assert_equal %w[help stop_confirmation start_confirmation], answers
      travel 61.minutes
      receive("help")
      assert_equal 4, answers.size
    end
  end

  test "a START sent before the STOP, but found after it, doesn't undo it" do
    freeze_time
    receive("STOP")
    receive("START", gateway_key: "a", received_at: 10.minutes.ago)
    assert TextOptOut.stopped?(NUMBER)
    travel 5.minutes
    receive("STOP") # again, so a START from in between doesn't count either
    receive("START", gateway_key: "b", received_at: 2.minutes.ago)
    assert TextOptOut.stopped?(NUMBER)
    travel 3.minutes
    receive("START")
    assert_not TextOptOut.stopped?(NUMBER)
  end

  test "a START with no date doesn't undo a STOP, and a second STOP found in the inbox isn't taken for the first" do
    receive("STOP")
    receive("START", gateway_key: "a")
    assert TextOptOut.stopped?(NUMBER)
    travel 1.hour
    receive("START")
    assert_not TextOptOut.stopped?(NUMBER)
    travel 1.hour
    receive("STOP", gateway_key: "b", received_at: Time.current)
    assert TextOptOut.stopped?(NUMBER)
  end

  test "a reply to a text that may have gone out is a reply" do
    texted!(@one).then { |text| Tenancy.with_business(@one) { text.update!(status: "not_sent", reason: "uncertain") } }
    assert_equal @one, receive("Yes, that works").business
    assert_equal "never_texted", receive("hi", sender: "2155550133").reason
  end

  test "a STOP from a number nobody has texted counts, and gets no answer" do
    with_text_gateway do
      receive("STOP")
      assert_empty answers
      assert_equal "stopped", queue_text.reason
    end
  end

  test "our answers to STOP still go when that business is switched off" do
    with_text_gateway do |gateway|
      texted!(@one, at: 1.hour.ago)
      @one.update!(texts_paused_at: Time.current)
      receive("STOP")
      TextSender.send_next
      assert_match(/won't get any more texts/, gateway.sent.sole.last)
    end
  end

  test "each automatic answer fits in one text" do
    TextMessage::AUTOMATIC.each { |kind| assert_operator TextAnswers.fetch(kind).length, :<=, 160, kind }
  end

  test "a reply goes to the business that last texted, unless two did in three days" do
    texted!(@one, at: 10.days.ago)
    texted!(@two, at: 5.days.ago)
    assert_equal [ "received", @two ], receive("Running late").then { [ _1.status, _1.business ] }
    texted!(@one, at: 1.day.ago)
    assert_equal @one, receive("Thanks").business
    texted!(@two, at: 1.hour.ago)
    assert_equal [ "unclear", nil ], receive("Can we move it?").then { [ _1.status, _1.business ] }
  end

  test "junk is quarantined with no answer, and deleted after 30 days" do
    with_text_gateway do
      texted!(@one, number: "2155550177", at: 100.days.ago)
      { "7726" => "not_a_number", "BANK-ALERT" => "not_a_number", "+447700900123" => "not_a_number", "+13025550187" => "never_texted", "2155550177" => "never_texted" }.each do |sender, reason|
        assert_equal [ "quarantined", reason ], receive("Claim your prize", sender:).then { [ _1.status, _1.reason ] }, sender
      end
      assert_equal "quarantined", receive("STOP", sender: "7726").status
      assert_empty answers
      travel 31.days
      kept = receive("new", sender: "7726")
      PruneIncomingTextsJob.perform_now
      assert_equal [ kept.id ], IncomingText.pluck(:id)
    end
  end

  test "one text by both routes is stored once, in either order; two alike are two" do
    texted!(@one)
    assert receive("yes")
    assert receive("yes")
    assert_nil receive("yes ", gateway_key: "a"), "the first one's inbox copy"
    assert_nil receive("yes", gateway_key: "b"), "the second one's"
    assert_nil receive("yes", gateway_key: "b"), "read again"
    assert receive("yes", gateway_key: "c")
    assert_nil receive("yes"), "the webhook's copy, late"
    assert receive("yes")
    assert_equal 4, IncomingText.count
  end

  test "a text the webhook brought isn't stored again when the inbox is read days later" do
    texted!(@one)
    sent = Time.current
    assert receive("yes")
    travel 3.days
    assert_nil receive("yes", gateway_key: "a", received_at: sent + 1.minute)
    assert receive("yes", gateway_key: "b", received_at: Time.current)
  end

  test "a bad encoding or an endless text can't break it" do
    text = receive("caf\xC3\xA9 \xFF\u0000".b + ("x" * 5000))
    assert_equal IncomingText::MAX_LENGTH, text.body.length
    assert text.body.start_with?("café")
    assert_nil receive("hi", sender: "  ")
  end

  test "deleting a business deletes its texts, and leaves the opt-out" do
    texted!(@one)
    receive("hello")
    receive("STOP")
    BusinessDeletion.run!(@one)
    assert_equal 0, IncomingText.where(business_id: @one.id).count
    assert TextOptOut.stopped?(NUMBER)
  end
end
