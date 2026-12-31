require "test_helper"

# NTF-07: a client's yes belongs to one number, and is kept as a record.
class TextConsentTest < ActiveSupport::TestCase
  setup do
    @business = businesses(:one)
    @client = texting_client(@business)
  end

  def state = as_business(@business) { ClientTexting.new(Client.find(@client.id)).state }

  test "it says who, when, how and the words, and one is active at a time" do
    as_business(@business) do
      @client.contact_methods.create!(kind: "phone", value: "(215) 555-0102")
      first = TextConsent.active.sole
      assert_equal first, TextConsent.give!(@client, number: "2155550100", source: "staff", how: "in_person", wording: "Again")
      second = TextConsent.give!(@client, number: "+1 215 555 0102", source: "staff", how: "in_person", wording: "Yes", by: users(:one))
      assert_equal [ second ], TextConsent.active.to_a
      assert_equal "other_number", first.reload.ended_reason
      assert_equal [ users(:one), "In person" ], [ second.recorded_by, second.given_label ]
      assert_nil TextConsent.give!(@client, number: "2155550999", source: "staff", how: "phone", wording: "Not theirs")
    end
  end

  test "changing or removing the number drops it; tidying how it's typed doesn't" do
    as_business(@business) do
      method = @client.contact_methods.sole
      method.update!(value: "(215) 555-0100", label: "Mobile")
      assert TextConsent.active.exists?
      method.update!(value: "2155550101")
      assert_not TextConsent.active.exists?
      assert_equal "number_removed", TextConsent.last.ended_reason

      TextConsent.give!(@client, number: "2155550101", source: "staff", how: "phone", wording: "Yes")
      @client.update!(contact_methods_attributes: [ { id: method.id, _destroy: "1" }, { kind: "email", value: "ana@example.com" } ])
      assert_not TextConsent.active.exists?
    end
  end

  test "a number and an address changed together are both saved" do
    as_business(@business) do
      client = Client.find(@client.id)
      client.properties.create!(address_line1: "1 Elm St", country: "US")
      client = Client.find(@client.id)
      assert client.update(contact_methods_attributes: [ { id: client.contact_methods.sole.id, value: "2155550107" } ],
                           properties_attributes: [ { id: client.properties.sole.id, address_line1: "2 Oak St" } ])
      assert_equal [ "2155550107", "2 Oak St" ], Client.find(@client.id).then { [ _1.contact_methods.sole.value, _1.properties.sole.address_line1 ] }
      assert_not TextConsent.active.exists?
    end
  end

  test "another client with the same number has to be asked" do
    as_business(@business) do
      other = Client.create!(display_name: "Sam", contact_methods_attributes: [ { kind: "phone", value: "2155550100" } ])
      assert_equal :not_asked, ClientTexting.new(other).state
    end
  end

  test "a client is on, not asked, stopped or has no number to text" do
    assert_equal :on, state
    TextOptOut.stop!("2155550100", keyword: "STOP")
    assert_equal :stopped, state
    as_business(@business) do
      TextConsent.active.sole.end!("staff")
      assert_nil TextConsent.give!(@client, number: "2155550100", source: "staff", how: "phone", wording: "Yes"), "only their START undoes a STOP"
      TextOptOut.start!("2155550100")
      TextConsent.give!(@client, number: "2155550100", source: "staff", how: "phone", wording: "Yes")
    end
    assert_equal :on, state
    as_business(@business) { TextConsent.active.sole.end!("staff") }
    assert_equal :not_asked, state
    as_business(@business) { @client.contact_methods.sole.update!(value: "+44 20 7946 0000") }
    assert_equal :no_number, state
  end

  test "erasing or deleting the client takes their yes and their texts, not their STOP" do
    texted!(@business)
    IncomingText.receive(sender: "2155550100", body: "Hello")
    IncomingText.receive(sender: "2155550100", body: "STOP")
    as_business(@business) do
      TextMessage.create!(number: "2155550100", kind: "help", body: "Help", status: "sent", attempted_at: Time.current) # ours, on no client
      ClientErasure.new(@client, by: users(:one)).erase!
      assert_equal [ 0, 0 ], [ TextConsent.count, TextMessage.count ]
    end
    assert_equal 0, IncomingText.where(business: @business).count
    assert TextOptOut.stopped?("2155550100")
    other = texting_client(@business, number: "2155550105")
    as_business(@business) { without_visits!(other).destroy! }
  end
end
