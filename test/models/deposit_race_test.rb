require "test_helper"

# PAY-07: a deposit's credits are worked out under PAY-06's lock (the quote's). Two work invoices
# sent at once, each wanting all of a $300 deposit, can't both take it: the second waits for the
# first and takes what's left.
class DepositRaceTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  # Pauses the first send once it has read the deposits, so the other send starts then.
  module PauseAfterReading
    def credits_for(...)
      result = super
      if (gate = Thread.current[:pause_after_reading])
        gate << true
        sleep 0.5
      end
      result
    end
  end
  QuoteDeposits.prepend(PauseAfterReading)

  setup do
    @business = businesses(:one)
    @owner = users(:one)
    @auto_jobs = @business.auto_create_jobs
    @quote, @deposit, @first, @second = as_business(@business) do
      @business.update_columns(auto_create_jobs: false)
      client = Client.create!(display_name: "Race #{SecureRandom.hex(3)}", contact_methods_attributes: [ { kind: "phone", value: "5550100100" } ])
      quote = Quote.start(client:)
      quote.sync_line_items([ { "key" => "a", "name" => "Phase A", "quantity" => "1", "unit_price" => "400" }, { "key" => "b", "name" => "Phase B", "quantity" => "1", "unit_price" => "400" } ])
      quote.save!
      quote.update_columns(status: "approved")
      deposit = QuoteDeposits.take!(quote.reload, kind: "amount", value: "300", by: @owner)
      deposit.mark_sent!(by: @owner, channel: "link")
      deposit.record_payment!(by: @owner, amount: "300", received_on: @business.today, payment_method: "cash")
      invoices = quote.line_items.map do |line|
        job = Job.from_quote!(quote.reload, picks: { line.id => "1" })
        job.complete!(by: @owner)
        Invoice.from_job!(job.reload, by: @owner)
      end
      [ quote, deposit, *invoices ]
    end
  end

  # Nothing here is rolled back: everything it made goes, and the business is as it was.
  teardown do
    return unless @quote

    as_business(@business) do
      client_id = @quote.client_id
      invoices = Invoice.where(client_id:)
      ids = invoices.ids
      jobs = Job.where(client_id:).ids
      InvoiceCredit.where(invoice_id: ids).delete_all
      Payment.where(invoice_id: ids).delete_all
      InvoiceEvent.where(invoice_id: ids).delete_all
      InvoiceSend.where(invoice_id: ids).delete_all
      ClientLink.where(linkable_type: "Invoice", linkable_id: ids).delete_all
      JobClaim.where(job_id: jobs).delete_all
      InvoiceJob.where(invoice_id: ids).delete_all
      InvoiceLineItem.where(invoice_id: ids).delete_all
      Invoice.where(id: ids).delete_all
      JobLineItem.where(job_id: jobs).delete_all
      Visit.where(job_id: jobs).delete_all
      ClientEvent.where(client_id:).delete_all
      Job.where(id: jobs).delete_all
      QuoteEvent.where(quote_id: @quote.id).delete_all
      QuoteLineItem.where(quote_id: @quote.id).delete_all
      Quote.where(id: @quote.id).delete_all
      Client.find(client_id).destroy!
    end
    ActiveRecord::Base.connection.execute("DELETE FROM document_sequences WHERE business_id = #{@business.id.to_i}")
    @business.update_columns(auto_create_jobs: @auto_jobs)
  end

  def send_in_thread(invoice, gate: nil)
    Thread.new do
      ActiveRecord::Base.connection_pool.with_connection do
        Thread.current[:pause_after_reading] = gate
        as_business(@business) { Invoice.find(invoice.id).mark_sent!(by: @owner, channel: "link") }
        :ok
      rescue StandardError => e
        e.class.name
      end
    end
  end

  test "two work invoices sent at once share the deposit, never apply it twice" do
    gate = Queue.new
    first = send_in_thread(@first, gate:)
    gate.pop
    second = send_in_thread(@second)
    assert_equal %i[ok ok], [ first.value, second.value ]
    as_business(@business) do
      applied = InvoiceCredit.counted.where(source_invoice_id: @deposit.id, kind: "deposit").sum(:amount_cents)
      assert_equal 300_00, applied
      assert_equal [ 100_00, 400_00 ], [ @first.reload.total_cents, @second.reload.total_cents ]
      assert_equal 0, QuoteDeposits.new(@quote.reload).summary.left
    end
  end
end
