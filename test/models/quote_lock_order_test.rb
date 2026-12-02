require "test_helper"

# QTE-09 with #507: everything that changes a quote's work and its jobs' Values takes the quote's
# lock first, then the jobs (JOB-09's order). A line added on site (its save refreshes the sibling
# jobs) racing marking work not going ahead, or completing a sibling, waits instead of deadlocking.
class QuoteLockOrderTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  # Pauses add_site_line! once it holds its locks (at its work entry), so the other side starts then.
  module PauseAtWorkEntry
    def create!(...)
      if (gate = Thread.current[:pause_at_work_entry])
        gate[:holding] << true
        sleep 0.5
      end
      super
    end
  end
  WorkEntry.singleton_class.prepend(PauseAtWorkEntry)

  setup do
    @business = businesses(:one)
    @owner = users(:one)
    @auto_jobs = @business.auto_create_jobs
    @quote, @j1, @j2 = as_business(@business) do
      @business.update_columns(auto_create_jobs: false)
      client = Client.create!(display_name: "Race #{SecureRandom.hex(3)}", contact_methods_attributes: [ { kind: "phone", value: "5550100100" } ])
      quote = Quote.start(client:)
      quote.set_discount("amount", "50")
      quote.sync_line_items([ { "key" => "t", "name" => "Trees", "quantity" => "10", "unit_price" => "100" }, { "key" => "s", "name" => "Shed", "quantity" => "2", "unit_price" => "100" } ])
      quote.save!
      quote.update_columns(status: "approved")
      trees = quote.line_items.find_by!(key: "t")
      @item = CatalogItem.create!(name: "Stump grinding #{SecureRandom.hex(3)}", unit: "each", unit_price: "78", taxable: true)
      [ quote, Job.from_quote!(quote.reload, picks: { trees.id => "5" }), Job.from_quote!(quote.reload, picks: { trees.id => "5" }) ]
    end
  end

  # Nothing here is rolled back: everything it made goes, and the business is as it was.
  teardown do
    return unless @quote

    as_business(@business) do
      client_id = @quote.client_id
      ids = Job.where(client_id:).ids
      WorkEntry.where(job_id: ids).delete_all
      JobClaim.where(job_id: ids).delete_all
      JobLineItem.where(job_id: ids).delete_all
      ClientEvent.where(client_id:).delete_all
      QuoteChangeOrder.where(quote_id: @quote.id).delete_all # QTE-10: an overrun drafted after work added on site (its lines cascade)
      Job.where(id: ids).delete_all
      QuoteEvent.where(quote_id: @quote.id).delete_all
      QuoteLineItem.where(quote_id: @quote.id).delete_all
      Quote.where(id: @quote.id).delete_all
      Client.find(client_id).destroy!
      @item&.destroy!
    end
    ActiveRecord::Base.connection.execute("DELETE FROM document_sequences WHERE business_id = #{@business.id.to_i}")
    @business.update_columns(auto_create_jobs: @auto_jobs)
  end

  def race
    holding = Queue.new
    site = Thread.new do
      ActiveRecord::Base.connection_pool.with_connection do
        Thread.current[:pause_at_work_entry] = { holding: }
        as_business(@business) { Job.find(@j1.id).add_site_line!(user: @owner, by: @owner, quantity: 1, catalog_item: @item) } # priced: its save changes the job's money
        :ok
      rescue StandardError => e
        e.class.name
      end
    end
    other = Thread.new do
      ActiveRecord::Base.connection_pool.with_connection do
        holding.pop
        as_business(@business) { yield }
        :ok
      rescue StandardError => e
        e.class.name
      end
    end
    [ site.value, other.value ]
  end

  test "a line added on site and marking work not going ahead wait for each other" do
    assert_equal %i[ok ok], race { Quote.find(@quote.id).drop_work!("s", quantity: "1", by: @owner) }
  end

  test "a line added on site and completing a sibling job wait for each other" do
    assert_equal %i[ok ok], race { Job.find(@j2.id).complete!(by: @owner) }
    as_business(@business) { [ @j1, @j2 ].each { |job| assert_equal job.reload.totals.total.cents, job.total_cents, "#{job.number}'s cached Value" } }
  end
end
