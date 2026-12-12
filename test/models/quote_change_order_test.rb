require "test_helper"

# QTE-10: change orders. Each kind of change, approval, decline, expiry, limits, overrun work (billed
# and unbilled jobs), versions, concurrent applies, and that QTE-09's figures stay one: after any
# change, Approved + changes − not going ahead − shortfall − billed − extra = Still expected, and
# Still expected is a progress invoice's Left to bill (QuoteProgress#forward_cents). Every test
# ends reconciled (JOB-09).
class QuoteChangeOrderTest < ActiveSupport::TestCase
  setup do
    @business = businesses(:one)
    @owner = users(:one)
    as_business(@business) { @business.update!(auto_create_jobs: false, quote_expiry_days: 30) }
  end

  teardown { assert_empty as_business(@business) { JobClaim.unreconciled_lines.pluck(:id) }, "claimed = the sum of live claims" }

  # Trees 10 × $100, gutters 1 × $200; 10% tax unless tax: nil.
  def approved_quote(tax: 10, discount: nil, lines: nil)
    @quote = as_business(@business) do
      client = Client.create!(display_name: "Pat Lee", contact_methods_attributes: [ { kind: "email", value: "pat@example.com" } ],
                              properties_attributes: [ { address_line1: "4 Oak Rd", billing: true } ])
      quote = Quote.start(client:, created_by: @owner)
      quote.tax_rate_list = tax ? [ Pricing::TaxRate.new(name: "State", percent: tax) ] : []
      quote.set_discount(*discount) if discount
      quote.sync_line_items(lines || [ { "key" => "t", "name" => "Tree removal", "quantity" => "10", "unit_price" => "100" },
                                       { "key" => "g", "name" => "Gutters", "quantity" => "1", "unit_price" => "200" } ])
      quote.save!
      quote.mark_sent!(by: @owner, channel: "link")
      quote.record_response!(:approve, by: @owner, signer_name: "Pat Lee", message: "By phone")
      quote.reload
    end
  end

  def line(key) = as_business(@business) { @quote.line_items.find_by!(key:).reload }
  def make(**quantities) = as_business(@business) { Job.from_quote!(@quote.reload, by: @owner, picks: quantities.to_h { [ line(_1.to_s).id, _2.to_s ] }) }
  def complete(job, done = {})
    as_business(@business) { job.reload.complete!(by: @owner, done: done.to_h { |name, quantity| [ job.line_items.find_by!(name:).id, quantity.to_s ] }) }
    job
  end
  def send!(invoice) = as_business(@business) { invoice.reload.mark_sent!(by: @owner, channel: "link") && invoice.reload }
  def totals = as_business(@business) { @quote.reload.progress.totals }
  def link = @link ||= as_business(@business) { @quote.reload.client_link! }

  # A change order from the quote, its rows changed by `edits` ({ key => { field => value } }) and
  # `added` rows; quote_discount: [kind, value].
  def change(edits = {}, added: [], quote_discount: nil, kind: "change", job: nil)
    as_business(@business) do
      order = QuoteChangeOrder.start!(@quote.reload, by: @owner, kind:, job:)
      rows = order.current_line_items.map do |item|
        { "key" => item.key, "name" => item.name, "quantity" => item.quantity_for_form, "unit_price" => item.unit_price.to_s,
          "taxable" => item.taxable ? "1" : "0", "discount_kind" => item.discount_kind.to_s, "discount_value" => item.discount_value.to_s }.merge(edits.fetch(item.key, {}))
      end
      order.assign_rows(rows + added.map { { "key" => SecureRandom.uuid, "taxable" => "1" }.merge(_1) })
      order.set_discount(*quote_discount) if quote_discount
      order.save!
      order.reload.tap { _1.line_items.load }
    end
  end

  def approve!(order, name: "Pat Lee")
    as_business(@business) do
      order.reload.mark_sent!(by: @owner, channel: "link") if order.draft?
      order.reload.record_response!(:approve, link:, version: order.reload.lock_version, signer_name: name, terms_accepted: "1", ip_address: "203.0.113.9")
    end
  end

  # QTE-09's rows add up, and Still expected is what a progress invoice would call Left to bill.
  def assert_one_figure(message = nil)
    as_business(@business) do
      quote = @quote.reload
      sums = quote.progress.totals
      assert_equal sums.still_expected, sums.approved + sums.added - sums.not_going_ahead - sums.shortfall - sums.billed - sums.extra_discount, message
      assert_equal sums.still_expected, quote.progress.forward_cents, message
      assert_equal sums.work_total, sums.billed + sums.still_expected, message
    end
  end

  test "an added line is a change order; approved by the client, it's on the quote as to do" do
    approved_quote
    order = change(added: [ { "name" => "Stump grinding", "quantity" => "2", "unit_price" => "120" } ])
    assert order.needs_approval?
    assert_equal [ "Stump grinding added (2)" ], order.summary
    assert_equal 264_00, as_business(@business) { order.total_change_cents }, "2 × $120 + 10% tax"
    assert_equal 1_320_00, totals.approved, "until approved the current version applies"

    response = approve!(order)
    assert response.approved?
    assert_equal order, response.change_order
    assert response.snapshot_intact? && response.signature_valid?
    assert_equal "Stump grinding added (2)", response.snapshot["changes"].sole
    order.reload
    assert_equal [ "approved", true ], [ order.status, order.in_effect? ]
    stump = as_business(@business) { @quote.reload.line_items.find_by!(name: "Stump grinding") }
    assert_equal [ 2, 2 ], [ stump.quantity.to_i, stump.to_do_quantity.to_i ]
    assert_equal 1_584_00, totals.approved
    assert_equal 0, totals.changes, "a change order isn't work added on site"
    assert_equal 1_584_00, totals.still_expected
    assert_equal 2, as_business(@business) { @quote.reload.revision }, "the version it replaced is kept (QTE-06)"
    assert_equal 1_320_00, as_business(@business) { @quote.revisions.sole.total.cents }
    assert_one_figure
  end

  test "a pure reduction applies at once" do
    approved_quote
    order = change({ "t" => { "quantity" => "8" }, "g" => { "unit_price" => "150" } }, quote_discount: [ "percent", "5" ])
    assert order.reduction?
    as_business(@business) { order.apply_reduction!(by: @owner) }
    assert_equal "applied", order.reload.status
    assert_equal [ 8, 150_00 ], [ line("t").quantity.to_i, line("g").unit_price_cents ]
    assert_equal 992_75, totals.approved, "$950 less 5%, plus tax"
    assert_equal 0, totals.changes
    assert_one_figure
  end

  test "a mixed change needs approval, and a smaller discount counts as raised" do
    approved_quote(discount: [ "amount", "100" ])
    mixed = change({ "t" => { "quantity" => "8" }, "g" => { "quantity" => "2" } })
    assert mixed.needs_approval?
    as_business(@business) { mixed.destroy! }
    order = change({}, quote_discount: [ "amount", "50" ])
    assert order.needs_approval?, "a smaller quote discount raises the price"
    as_business(@business) { order.destroy! }
    order = change({ "t" => { "discount_kind" => "percent", "discount_value" => "10" } })
    assert order.reduction?, "a new line discount lowers it"
    error = assert_raises(QuoteChangeOrder::Refused) { as_business(@business) { order.mark_sent!(by: @owner, channel: "link") } }
    assert_match "applies straight away", error.message
  end

  test "declined or expired, a change order lapses and nothing changes" do
    approved_quote
    order = change({ "t" => { "quantity" => "12" } })
    as_business(@business) { order.mark_sent!(by: @owner, channel: "email") }
    assert_equal @business.today + 30, order.reload.expires_on, "valid for the quote's usual period from the send"
    as_business(@business) { order.record_response!(:decline, link:, version: order.lock_version, message: "Too much") }
    assert_equal "declined", order.reload.status
    assert_equal 10, line("t").quantity.to_i

    order = change({ "t" => { "quantity" => "12" } })
    as_business(@business) { order.mark_sent!(by: @owner, channel: "link") }
    travel 31.days do
      assert as_business(@business) { order.reload.expired? }
      assert_raises(QuoteChangeOrder::NotOpen) { as_business(@business) { order.record_response!(:approve, link:, version: order.lock_version, signer_name: "Pat", terms_accepted: "1") } }
      assert_nil as_business(@business) { @quote.reload.waiting_change_order }
      assert_equal "sent", order.reload.status, "a page view writes nothing"
      as_business(@business) { QuoteChangeOrder.start!(@quote.reload, by: @owner) }
      assert_equal "expired", order.reload.status, "it lapses when the next change starts"
    end
    assert_equal 10, line("t").quantity.to_i
  end

  test "one change order waits at a time, and an old page's answer is refused" do
    approved_quote
    order = change({ "t" => { "quantity" => "12" } })
    assert_equal order, as_business(@business) { QuoteChangeOrder.start!(@quote.reload, by: @owner) }, "Change quote opens the waiting draft"
    as_business(@business) { order.mark_sent!(by: @owner, channel: "link") }
    error = assert_raises(QuoteChangeOrder::Refused) { as_business(@business) { QuoteChangeOrder.start!(@quote.reload, by: @owner) } }
    assert_match "one change order waits at a time", error.message
    assert_raises(QuoteChangeOrder::Changed) do
      as_business(@business) { order.reload.record_response!(:approve, link:, version: order.lock_version - 1, signer_name: "Pat", terms_accepted: "1") }
    end
    approve!(order)
    assert_raises(QuoteChangeOrder::NotOpen) { approve!(order) }
    assert_equal 1, as_business(@business) { QuoteResponse.where(change_order_id: order.id).count }
  end

  test "limits: a line can't go below what's booked, done, billed or not going ahead, nor be removed" do
    approved_quote
    make(t: 6)
    as_business(@business) { @quote.reload.drop_work!("t", quantity: "2", note: nil, by: @owner) }
    order = change({ "t" => { "quantity" => "7" } })
    assert_match "can't go below 8", as_business(@business) { order.problems.first }
    order = as_business(@business) do
      order.assign_rows([ { "key" => "t", "quantity" => "9" } ]) # gutters missing from the form
      order.save!
      order.reload
    end
    assert_equal %w[t g], as_business(@business) { order.current_line_items.map(&:key) }, "a quote line can't be removed here"
    assert_empty as_business(@business) { order.problems }
    as_business(@business) { order.apply_reduction!(by: @owner) }
    assert_equal 9, line("t").quantity.to_i
  end

  test "closed, archived and recurring quotes can't be changed" do
    approved_quote
    as_business(@business) { @quote.update_columns(closed_at: Time.current) }
    assert_raises(QuoteChangeOrder::Refused) { as_business(@business) { QuoteChangeOrder.start!(@quote.reload, by: @owner) } }
    as_business(@business) { @quote.update_columns(closed_at: nil, archived_at: Time.current) }
    assert_raises(QuoteChangeOrder::Refused) { as_business(@business) { QuoteChangeOrder.start!(@quote.reload, by: @owner) } }
  end

  test "new prices reach to-do work and open jobs; completed and billed work keeps its price" do
    approved_quote(tax: nil)
    done = complete(make(t: 4))
    invoice = send!(as_business(@business) { Invoice.from_job!(done.reload, by: @owner) })
    open = make(t: 3)
    order = change({ "t" => { "unit_price" => "120" } })
    approve!(order)
    assert_equal 120_00, as_business(@business) { open.reload.line_items.sole.unit_price_cents }, "an open job takes the new price"
    assert_equal 100_00, as_business(@business) { done.reload.line_items.sole.unit_price_cents }, "a completed job keeps its price"
    assert_equal 100_00, as_business(@business) { JobClaim.find_by!(job: done).kept_unit_price_cents }
    assert_equal 400_00 + 6 * 120_00 + 200_00, totals.approved, "4 kept at $100, the rest at $120"
    assert_equal invoice.total_cents, totals.billed
    assert_equal 6 * 120_00 + 200_00, totals.still_expected
    assert_equal 0, totals.changes
    assert_equal 0, as_business(@business) { done.reload.above_quote_cents }
    assert_one_figure

    order = change({ "t" => { "unit_price" => "90" } })
    as_business(@business) { order.apply_reduction!(by: @owner) }
    assert_equal 90_00, as_business(@business) { open.reload.line_items.sole.unit_price_cents }
    assert_equal 0, as_business(@business) { done.reload.above_quote_cents }, "a lowered price doesn't put kept work above the quote"
    assert_equal 400_00 + 6 * 90_00 + 200_00, totals.approved
    assert_one_figure
  end

  test "the figures agree with progress and final invoices, after an addition, a reduction and an overrun" do
    approved_quote(discount: [ "percent", "10" ])
    progress = send!(as_business(@business) { WorkBilling.bill_progress!(@quote.reload, by: @owner, percent: "30") })
    assert_one_figure("after progress")
    approve!(change({ "g" => { "quantity" => "2" } }, added: [ { "name" => "Hedge", "quantity" => "1", "unit_price" => "75" } ]))
    assert_one_figure("after an addition")
    job = complete(make(t: 10, g: 2), "Tree removal" => 10)
    send!(as_business(@business) { WorkBilling.bill_job!(job.reload, by: @owner, discount: "all") })
    assert_one_figure("after a final invoice")
    hedge = as_business(@business) { @quote.reload.line_items.find_by!(name: "Hedge") }
    approved = totals.approved
    order = change({ hedge.key => { "unit_price" => "60" } })
    as_business(@business) { order.apply_reduction!(by: @owner) }
    assert_equal approved - 13_50 * 1.1 * 100 / 100, totals.approved, "$15 less on the hedge, less 10%, plus 10% tax"
    assert_equal 0, totals.changes
    assert_one_figure("after a reduction")
    last = complete(make(hedge.key.to_sym => 1))
    send!(as_business(@business) { WorkBilling.bill_job!(last.reload, by: @owner, discount: "all") })
    assert_equal 0, totals.still_expected, "fully billed ends at $0"
    assert progress.total_cents.positive?
    assert_one_figure("fully billed")
  end

  test "overrun on an unbilled job: drafted at completion, approved, added to the job as done work" do
    approved_quote(tax: nil)
    job = make(t: 10)
    as_business(@business) { job.reload.complete!(by: @owner, done: { job.line_items.sole.id => "12" }) }
    assert_equal 10, as_business(@business) { job.reload.line_items.sole.quantity.to_i }, "the job takes what the quote has"
    order = as_business(@business) { @quote.reload.waiting_change_order }
    assert_equal [ "work_done", job.id ], [ order.kind, order.job_id ]
    assert_equal [ "Tree removal: 10 to 12" ], as_business(@business) { order.summary }
    assert_equal 1_200_00, totals.approved

    approve!(order)
    job_line = as_business(@business) { job.reload.line_items.sole }
    assert_equal [ 12, 12 ], [ job_line.quantity.to_i, job_line.booked_quantity.to_i ]
    assert_equal 12, line("t").quantity.to_i
    assert_equal 1_400_00, totals.approved
    assert_equal 1_400_00, totals.still_expected
    assert_equal 0, totals.changes
    assert as_business(@business) { @quote.reload.closed? } == false, "gutters are still to do"
    assert_one_figure
  end

  test "overrun on a billed job: approved, it's billed on its own invoice linked to the job; declined, nothing is billed" do
    approved_quote(tax: nil)
    job = complete(make(t: 10, g: 1))
    send!(as_business(@business) { Invoice.from_job!(job.reload, by: @owner) })
    assert as_business(@business) { @quote.reload.closed? }

    # Extra found after the job is complete: logged as work done by that job.
    order = as_business(@business) { QuoteChangeOrder.start!(@quote.reload, by: @owner, kind: "work_done", job:) }
    as_business(@business) do
      order.assign_rows(order.current_line_items.map { { "key" => _1.key, "quantity" => (_1.key == "t" ? "11" : _1.quantity_for_form), "unit_price" => _1.unit_price.to_s } })
      order.save!
    end
    approve!(order.reload)
    extra = as_business(@business) { Invoice.where(quote_id: @quote.id, status: "draft").sole }
    assert_equal [ job ], as_business(@business) { extra.jobs.to_a }
    assert_equal [ [ 1, line("t").id, nil ] ], as_business(@business) { extra.line_items.map { [ _1.quantity.to_i, _1.quote_line_item_id, _1.job_line_item_id ] } }
    assert_equal 10, as_business(@business) { job.reload.line_items.find_by!(name: "Tree removal").quantity.to_i }, "the billed job doesn't change"
    assert_equal 100_00, totals.still_expected
    send!(extra)
    assert_equal 0, totals.still_expected
    assert as_business(@business) { @quote.reload.closed? }
    assert_one_figure

    order = as_business(@business) { QuoteChangeOrder.start!(@quote.reload, by: @owner, kind: "work_done", job:) }
    as_business(@business) do
      order.assign_rows(order.current_line_items.map { { "key" => _1.key, "quantity" => _1.quantity_for_form, "unit_price" => _1.unit_price.to_s } } +
                        [ { "key" => "x", "name" => "Haul away", "quantity" => "1", "unit_price" => "50" } ])
      order.save!
      order.mark_sent!(by: @owner, channel: "link")
      order.reload.record_response!(:decline, link:, version: order.lock_version)
    end
    assert_equal 0, totals.still_expected, "declined: nothing is billed"
    assert_nil as_business(@business) { @quote.reload.line_items.find_by(name: "Haul away") }
  end

  test "a line added on site, approved, becomes the job's share of a new quote line" do
    approved_quote(tax: nil)
    job = make(t: 10)
    site = as_business(@business) { job.reload.add_site_line!(user: @owner, by: @owner, quantity: 1, name: "Fence repair").tap { _1.update!(unit_price: "600", price_pending: false) } }
    assert_equal 0, as_business(@business) { job.reload.above_quote_cents }, "#642 (D2): held until approved, so not billed above the quote"
    order = as_business(@business) { QuoteChangeOrder.draft_work_done!(job.reload, by: @owner) }
    assert_equal [ "Fence repair added" ], as_business(@business) { order.summary }
    approve!(order)
    fence = as_business(@business) { @quote.reload.line_items.find_by!(name: "Fence repair") }
    assert_equal site.id, as_business(@business) { fence.claims.sole.job_line_item_id }
    assert_equal 0, as_business(@business) { job.reload.above_quote_cents }, "#505's notice goes once the client approved the extra"
    assert_equal 0, totals.changes
    assert_one_figure
  end

  # #642 (Summit Air): refrigerant added on site from the catalog, offered, declined.
  def refrigerant_job(**picks)
    approved_quote(tax: nil)
    job = make(**picks.presence || { t: 10 })
    item = as_business(@business) { CatalogItem.create!(name: "Refrigerant", unit: "each", unit_price: "95") }
    site = as_business(@business) { job.reload.add_site_line!(user: @owner, by: @owner, quantity: 2, catalog_item: item) }
    order = as_business(@business) { QuoteChangeOrder.draft_work_done!(job.reload, by: @owner) || @quote.reload.waiting_change_order } # drafted once added
    [ job, site, order ]
  end

  def billed_names(invoice) = as_business(@business) { invoice.reload.line_items.map(&:name) }

  test "#642: declined, a line added on site is on no invoice and not in Still expected" do
    job, site, order = refrigerant_job
    assert_equal [ site.id ], as_business(@business) { order.line_items.filter_map(&:job_line_item_id) }
    assert_equal 1_200_00, totals.still_expected, "D2: held from the start, while the change order is a draft too"

    as_business(@business) { order.reload.mark_sent!(by: @owner, channel: "link") }
    assert_equal 1_200_00, totals.still_expected, "waiting: not billed until approved"
    assert_empty as_business(@business) { @quote.reload.progress.added }
    assert_equal 0, as_business(@business) { job.reload.above_quote_cents }, "it's asked, not above the quote unasked"
    assert_one_figure("waiting")

    as_business(@business) { order.reload.record_response!(:decline, link:, version: order.lock_version, message: "Nobody asked me") }
    complete(job)
    invoice = as_business(@business) { WorkBilling.bill_job!(job.reload, by: @owner) }
    assert_equal [ "Tree removal" ], billed_names(invoice)
    send!(invoice)
    assert_equal 200_00, totals.still_expected, "the gutters only"
    assert_equal 0, totals.changes
    assert_one_figure("declined")
    error = assert_raises(WorkBilling::Refused) { as_business(@business) { WorkBilling.bill_job!(job.reload, by: @owner) } }
    assert_match "the client hasn't approved", error.message
    assert_not as_business(@business) { WorkBilling.billable?(job.reload) }

    # Asked again and approved: it's claimed onto the quote and bills.
    again = as_business(@business) { QuoteChangeOrder.draft_work_done!(job.reload, by: @owner, asked_again: true) }
    assert_includes as_business(@business) { QuoteChangeOrder.held_job_line_ids([ site.id ]) }, site.id, "declined stays held while the new ask is a draft"
    approve!(again)
    assert as_business(@business) { WorkBilling.billable?(job.reload) }
    assert_equal [ "Refrigerant" ], billed_names(as_business(@business) { WorkBilling.bill_job!(job.reload, by: @owner) })
    assert_one_figure("approved")
  end

  test "#642: approved by the client, or marked approved by staff, the line bills with the job" do
    job, _site, order = refrigerant_job
    approve!(order)
    complete(job)
    assert_equal [ "Tree removal", "Refrigerant" ], billed_names(as_business(@business) { WorkBilling.bill_job!(job.reload, by: @owner) })
    assert_one_figure

    job, _site, order = refrigerant_job
    as_business(@business) do
      @business.update!(staff_approve_change_orders: true)
      order.reload.mark_sent!(by: @owner, channel: "link")
      order.reload.record_response!(:approve, by: @owner, version: order.lock_version, signer_name: "Pat Lee", message: "Agreed on the phone")
    end
    complete(job)
    assert_equal [ "Tree removal", "Refrigerant" ], billed_names(as_business(@business) { WorkBilling.bill_job!(job.reload, by: @owner) })
    assert_one_figure
  end

  test "#642: expired or withdrawn, the line isn't billed; the quote's Create invoice and progress leave it out too" do
    job, site, order = refrigerant_job(t: 10, g: 1)
    as_business(@business) { order.reload.mark_sent!(by: @owner, channel: "link") }
    assert_equal 0, as_business(@business) { BillingLedger.new(quote: @quote.reload).left_cents(site.reload) }, "no progress on it"
    travel 31.days do
      assert as_business(@business) { order.reload.expired? }
      complete(job)
      invoice = as_business(@business) { WorkBilling.bill_quote!(@quote.reload, by: @owner) }
      assert_equal [ "Tree removal", "Gutters" ], billed_names(invoice)
      assert_equal 1_200_00, totals.still_expected, "the draft, without the refrigerant"
      send!(invoice)
      assert_equal 0, totals.still_expected
      assert_one_figure("expired")
    end

    job, site, order = refrigerant_job
    as_business(@business) { order.reload.mark_sent!(by: @owner, channel: "link") && order.reload.withdraw!(by: @owner) }
    complete(job)
    assert_not_includes billed_names(as_business(@business) { WorkBilling.bill_job!(job.reload, by: @owner) }), "Refrigerant"
    assert_includes as_business(@business) { QuoteChangeOrder.held_job_line_ids([ site.id ]) }, site.id
  end

  # #642, D2 (Blue Lagoon): a line the office adds with Edit items goes through a change order too.
  test "#642 D2: a line added with Edit items isn't billed until approved; staff can record a phone approval" do
    approved_quote(tax: nil)
    job = make(t: 10)
    haul = as_business(@business) { job.reload.line_items.create!(name: "Haul away", quantity: 1, unit_price: "50", position: 9) }
    assert_equal [ haul.id ], as_business(@business) { QuoteChangeOrder.held_job_line_ids([ haul.id ]).to_a }
    assert_equal 1_000_00, as_business(@business) { job.reload.totals.total.cents }, "not in the job's Value until approved"
    assert_equal 1_000_00, as_business(@business) { Job.find(job.id).total_cents }, "the cached Value too"
    complete(job)
    order = as_business(@business) { @quote.reload.waiting_change_order }
    assert_equal [ haul.id ], as_business(@business) { order.line_items.filter_map(&:job_line_item_id) }, "completion drafts it for the client"
    assert_equal [ "Tree removal" ], billed_names(as_business(@business) { WorkBilling.bill_job!(job.reload, by: @owner) })
    assert_one_figure("held")

    as_business(@business) do
      @business.update!(staff_approve_change_orders: true)
      order.reload.mark_sent!(by: @owner, channel: "link")
      order.reload.record_response!(:approve, by: @owner, version: order.lock_version, signer_name: "Pat Lee", message: "Agreed on the phone")
    end
    assert_empty as_business(@business) { QuoteChangeOrder.held_job_line_ids([ haul.id ]) }
    assert_equal 1_050_00, as_business(@business) { Job.find(job.id).total_cents }, "approved: in the Value"
    assert_one_figure("approved by phone")
  end

  def as_used_quote
    @mulch = as_business(@business) { CatalogItem.create!(name: "Chemicals", unit: "each", unit_price: "12", billed_as_used: true) }
    approved_quote(tax: nil, lines: [ { "key" => "t", "name" => "Tree removal", "quantity" => "10", "unit_price" => "100" },
                                      { "key" => "c", "name" => "Chemicals", "quantity" => "3", "unit_price" => "12", "catalog_item" => @mulch.uid } ])
  end

  test "#642 D2: a Billed as used service on the quote bills as used, without a change order" do
    as_used_quote
    chemicals = line("c")
    assert_equal [ true, 0 ], [ chemicals.billed_as_used, chemicals.quantity.to_i ], "its quantity isn't counted: the client approves its price each"
    assert_equal 1_000_00, as_business(@business) { @quote.reload.totals.total.cents }
    job = make(t: 10)
    used = as_business(@business) { job.reload.add_site_line!(user: @owner, by: @owner, quantity: 3, catalog_item: @mulch) }
    office = as_business(@business) { job.reload.line_items.create!(name: "Chemicals", catalog_item: @mulch, quantity: 1, unit_price: "12", position: 9) }
    dearer = as_business(@business) { job.reload.line_items.create!(name: "Chemicals", catalog_item: @mulch, quantity: 1, unit_price: "15", position: 10) }
    assert_equal [ dearer.id ], as_business(@business) { QuoteChangeOrder.held_job_line_ids([ used.id, office.id, dearer.id ]).to_a }, "above the quote's price, it's asked"
    assert_equal 0, as_business(@business) { job.reload.above_quote_cents }
    complete(job)
    order = as_business(@business) { @quote.reload.waiting_change_order }
    assert_equal [ dearer.id ], as_business(@business) { order.line_items.filter_map(&:job_line_item_id) }
    assert_equal [ "Tree removal", "Chemicals", "Chemicals" ], billed_names(as_business(@business) { WorkBilling.bill_job!(job.reload, by: @owner) })
    assert_one_figure("as used")

    order = as_business(@business) { order.reload }
    as_business(@business) { order.line_items.find { _1.quote_line_item_id == chemicals.id }.quantity = 2 }
    assert_includes as_business(@business) { order.problems }, "Chemicals is billed as used, so its quantity stays as it is."
  end

  test "#642 D2: a job without a quote bills as entered" do
    job = as_business(@business) do
      client = Client.create!(display_name: "Sam Ray", contact_methods_attributes: [ { kind: "phone", value: "5550100101" } ])
      Job.create!(client:, title: "Repair", line_items_attributes: [ { name: "Valve", quantity: 1, unit_price: "40" } ])
    end
    assert_empty as_business(@business) { QuoteChangeOrder.held_job_line_ids(job.line_items.ids) }
  end

  test "#642: a draft invoice that took the line before it was held isn't sent with it" do
    approved_quote(tax: nil)
    job = complete(make(t: 10))
    invoice = as_business(@business) { WorkBilling.bill_job!(job.reload, by: @owner) }
    as_business(@business) do # a draft from before D2 that bills a line the quote doesn't have
      haul = job.line_items.create!(name: "Haul away", quantity: 1, unit_price: "50", position: 9)
      invoice.reload.line_items.build(key: "h", name: "Haul away", quantity: 1, job_line_item: haul, final: true, position: 9).tap { _1.unit_price = "50" }.save!
    end
    error = assert_raises(Invoice::UnapprovedWork) { send!(invoice) }
    assert_match "Haul away is work beyond the quote the client hasn't approved", error.message
    assert as_business(@business) { invoice.reload.draft? }
  end

  test "#642: another business's lines are never held or offered from here" do
    _job, site, order = refrigerant_job
    as_business(@business) { order.reload.mark_sent!(by: @owner, channel: "link") }
    as_business(businesses(:two)) do
      assert_empty QuoteChangeOrder.held_job_line_ids([ site.id ])
      assert_empty QuoteChangeOrder.as_used_job_line_ids([ site.id ])
      assert_empty QuoteChangeOrder.offers_for([ site.id ])
    end
  end

  test "logging more than the quote has drafts the overrun change order" do
    approved_quote(tax: nil)
    job = make(t: 10)
    as_business(@business) { job.reload.log_work!(user: @owner, by: @owner, totals: { job.line_items.sole.id => "11" }) }
    order = as_business(@business) { @quote.reload.waiting_change_order }
    assert_equal [ "work_done", "Tree removal: 10 to 11" ], [ order.kind, as_business(@business) { order.summary.sole } ]
    approve!(order)
    assert_equal 11, as_business(@business) { job.reload.line_items.sole.quantity.to_i }, "added to the open job"
    assert_one_figure
  end

  test "concurrent applies: only one answer is recorded" do
    approved_quote
    order = change({ "t" => { "quantity" => "12" } })
    as_business(@business) { order.mark_sent!(by: @owner, channel: "link") }
    version = order.reload.lock_version
    results = 2.times.map do
      Thread.new do
        ActiveRecord::Base.connection_pool.with_connection do
          as_business(@business) { QuoteChangeOrder.find(order.id).record_response!(:approve, link: ClientLink.find(link.id), version:, signer_name: "Pat", terms_accepted: "1") && :ok }
        rescue QuoteChangeOrder::NotOpen, QuoteChangeOrder::Changed
          :refused
        end
      end
    end.map(&:value)
    assert_equal %i[ok refused], results.sort
    assert_equal 12, line("t").quantity.to_i
  ensure
    as_business(@business) { QuoteChangeOrder.where(quote_id: @quote&.id).find_each { |o| QuoteResponse.where(change_order_id: o.id).delete_all } } if @quote && !use_transactional_tests
  end

  test "Quote the rest starts a draft with what completed jobs did short" do
    approved_quote
    complete(make(t: 6), "Tree removal" => 4)
    copy = as_business(@business) { @quote.reload.quote_the_rest!(by: @owner) }
    assert copy.draft?
    assert_equal @quote.id, copy.rest_of_quote_id
    assert_equal [ [ "Tree removal", 2 ] ], copy.line_items.map { [ _1.name, _1.quantity.to_i ] }
  end

  test "erasing the client scrubs a change order's note, its lines and its answer" do
    approved_quote
    order = change(added: [ { "name" => "Pat's shed", "quantity" => "1", "unit_price" => "50" } ])
    as_business(@business) { order.update!(message: "Pat Lee asked for it") }
    approve!(order, name: "Pat Lee")
    as_business(@business) { ClientErasure.new(@quote.client.reload, by: @owner).erase! }
    as_business(@business) do
      order.reload
      assert_nil order.message
      assert_no_match "Pat", order.line_items.map(&:name).join
      response = order.response
      assert_not_equal "Pat Lee", response.signer_name
      assert response.signature_valid?
    end
  end

  test "another business's change orders are not found" do
    approved_quote
    order = change({ "t" => { "quantity" => "12" } })
    as_business(businesses(:two)) { assert_raises(ActiveRecord::RecordNotFound) { QuoteChangeOrder.find_by_param!(order.uid) } }
  end
end
