require "test_helper"

# #618: the test client is the member (their name and sign-in email), reused while it's active,
# kept to its own business; archiving takes its quotes along and refuses a real client.
class TestClientTest < ActiveSupport::TestCase
  setup do
    @business = businesses(:one)
    @owner = users(:one)
  end

  test "one test client per member, reused while active; a new one once it's archived" do
    as_business(@business) do
      first = TestClient.for(@owner)
      assert first.test_client?
      assert_equal [ @owner.full_name, @owner.email ], [ first.display_name, first.primary_email.value ]
      assert_equal first, TestClient.for(@owner)
      first.archive!
      assert_not_equal first, TestClient.for(@owner)
    end
    assert_equal 0, as_business(businesses(:two)) { Client.test_clients.count }, "never another business's"
  end

  test "a test quote or invoice without catalog prices is made from the industry's or generic lines" do
    as_business(@business) do
      quote = TestClient.quote!(@owner)
      assert_equal "Test quote", quote.title
      assert quote.line_items.any?
      assert quote.totals.total.positive?

      invoice = TestClient.invoice!(@owner)
      assert_equal quote.client, invoice.client
      assert invoice.line_items.any?
    end
  end

  test "archiving refuses a real client" do
    as_business(@business) do
      real = Client.create!(display_name: "Maria", contact_methods_attributes: [ { kind: "phone", value: "5550100100" } ])
      assert_raises(ArgumentError) { TestClient.archive!(real, by: @owner) }
      assert_not real.reload.archived?
    end
  end
end
