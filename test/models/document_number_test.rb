require "test_helper"

class DocumentNumberTest < ActiveSupport::TestCase
  test "numbers are sequential per business and per kind" do
    one, two = businesses(:one), businesses(:two)
    assert_equal "Q-0001", one.next_document_number(:quote)
    assert_equal "Q-0002", one.next_document_number(:quote)
    assert_equal "INV-0001", one.next_document_number(:invoice)
    assert_equal "Q-0001", two.next_document_number(:quote)
  end

  test "formats past four digits without truncating" do
    assert_equal "INV-12345", DocumentNumber.format(:invoice, 12_345)
  end

  test "a prefix ending in a dash gets one dash, and issued numbers stay as they are (#493)" do
    business = businesses(:one)
    business.update_column(:quote_number_prefix, "SUM-Q-")
    issued = as_business(business) do
      Quote.start(client: Client.create!(display_name: "Maria Lopez", contact_methods_attributes: [ { kind: "phone", value: "5550100100" } ]))
    end
    assert_equal "SUM-Q-0001", issued.number
    business.update!(quote_number_prefix: "sum-q-", invoice_number_prefix: "INV--")
    assert_equal [ "SUM-Q", "INV" ], [ business.quote_number_prefix, business.invoice_number_prefix ]
    assert_equal "SUM-Q-0002", business.next_document_number(:quote)
    # A prefix saved with its dash before it was trimmed still gives one dash.
    business.update_column(:invoice_number_prefix, "OLD-")
    assert_equal "OLD-0001", business.next_document_number(:invoice)
    issued.update_column(:number, "SUM-Q--0001") # issued before this fix
    business.update!(quote_number_prefix: "NEW")
    assert_equal "SUM-Q--0001", issued.reload.number
  end

  test "trailing dashes and the spaces among them are trimmed from a prefix (#493)" do
    assert_equal "ABC-Q", DocumentNumber.trim_prefix(" ABC-Q - ")
    assert_equal "ABC-Q-0007", DocumentNumber.format(:quote, 7, prefix: "ABC-Q -")
    business = businesses(:one)
    business.update!(quote_number_prefix: "abc-q -")
    assert_equal "ABC-Q", business.quote_number_prefix
  end

  test "unknown kinds raise" do
    assert_raises(DocumentNumber::UnknownKind) { businesses(:one).next_document_number(:receipt) }
  end

  test "#591: requests are R-0001 and support tickets Ticket T-0001, counted per business" do
    one, two = businesses(:one), businesses(:two)
    request = ->(business) do
      as_business(business) do
        client = Client.create!(display_name: "Maria Lopez", contact_methods_attributes: [ { kind: "phone", value: "5550100100" } ])
        ServiceRequest.create!(client:, description: "Leaves")
      end
    end
    assert_equal %w[R-0001 R-0002], [ request.(one).number, request.(one).number ]
    second = request.(two)
    assert_equal [ "R-0001", "R-0001" ], [ second.number, second.reference ], "each business counts its own"
    assert_equal [ second ], as_business(two) { ServiceRequest.search("r-0001").to_a }, "found by its number, in its own business only"
    %w[1 r1 R-1 r-001 R0001].each { |typed| assert_equal [ second ], as_business(two) { ServiceRequest.search(typed).to_a }, typed }
    assert_equal "R-12345", ServiceRequest.number_from("12345")

    tickets = as_business(one) { 2.times.map { SupportTicket.open!(opened_by: users(:one), subject: "Help", category: "question", body: "?") } }
    assert_equal [ "Ticket T-0001", "Ticket T-0002" ], tickets.map(&:reference)
    assert_equal "Re: Help [Ticket T-0001]", SupportMail.subject_for(tickets.first)
  end
end

# Real concurrency needs real commits, so this test runs outside a transaction.
class DocumentNumberConcurrencyTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  teardown { DocumentSequence.where(business: businesses(:one)).delete_all }

  test "concurrent requests never get the same number" do
    business = businesses(:one)
    threads = [ ActiveRecord::Base.connection_pool.size - 1, 2 ].max
    numbers = Array.new(threads) do
      Thread.new do
        ActiveRecord::Base.connection_pool.with_connection { Array.new(20) { business.next_document_number(:invoice) } }
      end
    end.flat_map(&:value)

    assert_equal threads * 20, numbers.uniq.size
    assert_equal (1..threads * 20).map { DocumentNumber.format(:invoice, _1) }.sort, numbers.sort
  end
end
