require "test_helper"

# QTE-09: where an approved quote's work stands (QuoteProgress), work marked "Not going ahead",
# cancel's two choices, closing, and the timeline. Every test ends reconciled (JOB-09), and no
# line's claims and dropped work pass its quantity (the database's check).
class QuoteProgressTest < ActiveSupport::TestCase
  setup do
    @business = businesses(:one)
    @owner = users(:one)
    as_business(@business) { @business.update!(auto_create_jobs: false) }
  end

  teardown { assert_empty as_business(@business) { JobClaim.unreconciled_lines.pluck(:id) }, "claimed = the sum of live claims" }

  # Trees 10 × $100, gutters 1 × $200, shed 1 × $500; 10% tax unless tax: nil.
  def approved_quote(tax: 10, discount: nil, lines: nil)
    @quote = as_business(@business) do
      client = Client.create!(display_name: "Pat Lee", contact_methods_attributes: [ { kind: "phone", value: "5550100100" } ], properties_attributes: [ { address_line1: "4 Oak Rd", billing: true } ])
      quote = Quote.start(client:, created_by: @owner)
      quote.tax_rate_list = tax ? [ Pricing::TaxRate.new(name: "State", percent: tax) ] : []
      quote.set_discount("amount", discount) if discount
      quote.internal_notes = "Gate code 1234"
      quote.sync_line_items(lines || [ { "key" => "t", "name" => "Tree removal", "quantity" => "10", "unit_price" => "100" },
                                       { "key" => "g", "name" => "Gutters", "quantity" => "1", "unit_price" => "200" },
                                       { "key" => "s", "name" => "Shed", "quantity" => "1", "unit_price" => "500" } ])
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
  def progress = as_business(@business) { @quote.reload.progress.tap(&:rows) }
  def parts(key) = as_business(@business) { @quote.reload.progress.rows.find { _1.line.key == key }.parts }
  def states(key) = parts(key).map { [ _1.state, _1.quantity.to_i ] }
  def totals = as_business(@business) { @quote.reload.progress.totals }
  def send!(invoice) = as_business(@business) { invoice.reload.mark_sent!(by: @owner, channel: "link") && invoice.reload }
  def drop(key, quantity = nil, note: nil) = as_business(@business) { @quote.reload.drop_work!(key, quantity:, note:, by: @owner) }
  def events(kind) = as_business(@business) { @quote.client.events.where(kind:).order(:id).to_a }

  test "each line shows to do, booked, done and billed, split by quantity" do
    approved_quote
    trees = make(t: 6)
    gutters = make(g: 1)
    as_business(@business) { trees.visits.create!(scheduled_on: @business.today + 3, timing: "anytime", duration_minutes: 60) }

    assert_equal [ [ :booked, 6 ], [ :to_do, 4 ] ], states("t")
    assert_equal @business.today + 3, parts("t").first.on
    assert_equal [ [ :to_do, 1 ] ], states("g"), "a job with nothing booked reads To do"
    assert_equal [ [ :to_do, 1 ] ], states("s")

    complete(gutters)
    done = parts("g").sole
    assert_equal [ :done, @business.today ], [ done.state, done.on ]

    invoice = as_business(@business) { Invoice.from_job!(gutters.reload, by: @owner) }
    assert_equal :done, parts("g").sole.state, "a draft isn't billed"
    send!(invoice)
    assert_equal [ :billed, invoice ], [ parts("g").sole.state, parts("g").sole.invoice ]
    assert_equal "1 of 3 done", progress.done_label
  end

  test "a shortfall reads Done: 5 of 6 and counts in Shortfall" do
    approved_quote(tax: nil)
    trees = make(t: 6)
    complete(trees, "Tree removal" => 5)
    assert_equal [ [ :done, 5 ], [ :to_do, 4 ] ], states("t")
    assert_equal 6, parts("t").first.of
    assert_equal 100_00, totals.shortfall
    assert_equal 1_700_00, totals.approved
    assert_equal 1_600_00, totals.still_expected
  end

  test "the totals: approved, not going ahead, billed and still expected, with tax" do
    approved_quote # $1,700 + 10%
    assert_equal as_business(@business) { @quote.total_cents }, totals.approved
    assert_equal 1_870_00, totals.approved
    assert_equal [ 0, 0, 0, 1_870_00 ], [ totals.not_going_ahead, totals.shortfall, totals.billed, totals.still_expected ]
    assert_not totals.deposits.any?, "no deposits (PAY-07)"

    drop("s", note: "You're keeping the shed")
    assert_equal 550_00, totals.not_going_ahead
    assert_equal 1_320_00, totals.still_expected

    job = complete(make(t: 10, g: 1))
    invoice = as_business(@business) { Invoice.from_job!(job.reload, by: @owner) }
    assert_equal 1_320_00, totals.still_expected, "Billed only once the invoice is sent"
    send!(invoice)
    assert_equal 1_320_00, totals.billed
    assert_equal 0, totals.still_expected
    assert_equal as_business(@business) { @quote.progress.still_expected_cents }, totals.still_expected
  end

  test "the quote's discount comes off each total by its part" do
    approved_quote(tax: nil, discount: "170") # 10% of $1,700 off, spread by value
    assert_equal 1_530_00, totals.approved
    drop("s")
    assert_equal 450_00, totals.not_going_ahead, "the shed's $500 less its $50 part"
    assert_equal 1_080_00, totals.still_expected
  end

  test "progress billed shows Billed $X of $Y and counts in Billed" do
    approved_quote(tax: nil)
    job = make(g: 1)
    invoice = as_business(@business) { WorkBilling.bill_progress!(job.reload, by: @owner) }
    as_business(@business) do
      invoice.line_items.first.update!(quantity: 1, unit_price: "80")
    end
    assert_equal 0, as_business(@business) { @quote.reload.progress.rows.find { _1.line.key == "g" }.progress_cents }, "a draft isn't billed"
    send!(invoice)
    row = as_business(@business) { @quote.reload.progress.rows.find { _1.line.key == "g" } }
    assert_equal [ 80_00, 200_00 ], [ row.progress_cents, row.value_cents ]
    assert_equal 80_00, totals.billed
    assert_equal 1_620_00, totals.still_expected
  end

  test "progress can't bill work marked not going ahead, and progress already on it is over-billed" do
    approved_quote(tax: nil)
    make(t: 4) # part of the trees is in a job: the line isn't done
    drop("t", "6")
    invoice = as_business(@business) { WorkBilling.bill_progress!(@quote.reload, by: @owner) }
    trees = as_business(@business) { invoice.line_items.find_by!(name: "Tree removal") }
    assert_equal 400_00, as_business(@business) { BillingLedger.subtotal_cents(trees) }, "the 4 trees in the job, not the 6 dropped"

    as_business(@business) { invoice.line_items.where.not(name: "Shed").destroy_all }
    send!(invoice)
    drop("s", note: "Keeping the shed")
    assert_equal [ 0, 0 ], [ totals.over_billed, totals.changes ], "the next bill takes it off (PAY-08), so it's already out of what's expected"
    assert_equal 500_00, as_business(@business) { @quote.reload.progress.ledger.summary[:over_billed] }, "staff still see it on the job"
    assert_equal 500_00, totals.billed
    assert_equal 1_700_00 - 600_00 - 500_00 - 500_00, totals.still_expected
  end

  test "work dropped after it was billed as progress is over-billed, not a change to the work (#756)" do
    approved_quote(lines: [ { "key" => "a", "name" => "Mowing", "quantity" => "8", "unit_price" => "100" },
                            { "key" => "b", "name" => "Hedges", "quantity" => "4", "unit_price" => "154.73", "discount_kind" => "percent", "discount_value" => "5" } ])
    send!(as_business(@business) { WorkBilling.bill_progress!(@quote.reload, by: @owner) })
    drop("b", "1")
    assert_equal 0, totals.changes, "nothing was added"
    assert_equal [ 161_69, 161_69, 0 ], [ totals.not_going_ahead, totals.over_billed, totals.still_expected ]
  end

  test "work dropped with no room left for its part of the discount is over-billed by that much (#756)" do
    approved_quote(discount: "151.65", lines: [ { "key" => "a", "name" => "Mowing", "quantity" => "3", "unit_price" => "87.20" },
                                                { "key" => "b", "name" => "Permits", "quantity" => "4", "unit_price" => "69.54", "taxable" => "0" },
                                                { "key" => "c", "name" => "Shed", "quantity" => "1", "unit_price" => "497.11" } ])
    send!(as_business(@business) { Invoice.from_job!(complete(make(a: 3, b: 3)).reload, by: @owner) })
    send!(as_business(@business) { WorkBilling.bill_progress!(@quote.reload, by: @owner) })
    drop("b")
    assert_equal [ 0, 0 ], [ totals.changes, totals.still_expected ]
    assert_equal totals.not_going_ahead, totals.over_billed
  end

  # #642 (D2): a "Billed as used" service on the quote; anything else added waits for a change order.
  def default_lines(*more) = [ { "key" => "t", "name" => "Tree removal", "quantity" => "10", "unit_price" => "100" },
                               { "key" => "g", "name" => "Gutters", "quantity" => "1", "unit_price" => "200" },
                               { "key" => "s", "name" => "Shed", "quantity" => "1", "unit_price" => "500" }, *more ]
  def as_used(name, price) = as_business(@business) { CatalogItem.create!(name:, unit: "each", unit_price: price, billed_as_used: true) }
  def as_used_row(item, price) = { "key" => item.name.parameterize, "name" => item.name, "quantity" => "1", "unit_price" => price, "catalog_item" => item.uid }

  test "lines added during the work are listed with what was billed for them" do
    downspout = as_used("Downspout", "40")
    approved_quote(tax: nil, lines: default_lines(as_used_row(downspout, "40")))
    job = make(g: 1)
    as_business(@business) { job.reload.add_site_line!(user: @owner, by: @owner, quantity: 1, name: "Bracket") } # D2: held, never listed here
    as_business(@business) { job.reload.add_site_line!(user: @owner, by: @owner, quantity: 1, catalog_item: downspout) }
    added = as_business(@business) { @quote.reload.progress.added.sole }
    assert_equal [ "Downspout", nil ], [ added.line.name, added.billed_cents ]

    as_business(@business) { job.reload.complete!(by: @owner, prices: { job.line_items.find_by!(name: "Bracket").id => "15" }) }
    send!(as_business(@business) { Invoice.from_job!(job.reload, by: @owner) })
    added = as_business(@business) { @quote.reload.progress.added.sole }
    assert_equal 40_00, added.billed_cents
    assert_equal [ 240_00, 40_00, 1_500_00 ], [ totals.billed, totals.added, totals.still_expected ], "the trees and shed are still expected"
  end

  test "marking not going ahead: part or all of what's to do, with a note; undo puts it back" do
    approved_quote
    make(t: 6)
    error = assert_raises(Quote::WorkRefused) { drop("t", "5") }
    assert_equal "Tree removal: 4 of 10 to do, not 5.", error.message
    drop("t", "3", note: "Those three can stay")
    assert_equal [ [ :to_do, 7 ], [ :not_going_ahead, 3 ] ], states("t"), "an unbooked job's trees and the rest to do read as one"

    assert_equal "Those three can stay", parts("t").last.note
    assert_equal 1, line("t").to_do_quantity

    # It can't be booked: JOB-09's check counts it.
    error = assert_raises(QuoteWork::Refused) { make(t: 2) }
    assert_match "1 of 10 to do", error.message
    assert_match "3 not going ahead", error.message
    assert_raises(ActiveRecord::CheckViolation, "the database refuses more than the line") do
      as_business(@business) { QuoteLineItem.transaction(requires_new: true) { QuoteLineItem.where(id: line("t").id).update_all("not_going_ahead_quantity = 5") } }
    end

    as_business(@business) { @quote.reload.restore_work!("t", by: @owner) }
    assert_equal 4, line("t").to_do_quantity
    assert_nil line("t").not_going_ahead_note
    error = assert_raises(Quote::WorkRefused) { as_business(@business) { @quote.reload.restore_work!("t", by: @owner) } }
    assert_equal "Tree removal has nothing marked not going ahead.", error.message
    assert_raises(ActiveRecord::RecordNotFound) { drop("nope") }
  end

  test "cancelling a job: Rebook later frees the work, Not going ahead drops it; a reopen onto dropped work is refused" do
    approved_quote
    first = make(t: 6)
    as_business(@business) { first.reload.cancel!(by: @owner, reason: "Crew sick") }
    assert_equal 10, line("t").to_do_quantity

    second = make(t: 6)
    as_business(@business) { second.reload.cancel!(by: @owner, reason: "Client said no", work: "not_going_ahead", note: "Six trees stay") }
    assert_equal [ 4, 6, "Six trees stay" ], [ line("t").to_do_quantity, line("t").not_going_ahead_quantity, line("t").not_going_ahead_note ]
    error = assert_raises(QuoteWork::Refused) { as_business(@business) { second.reload.reopen! } }
    assert_match "can't be reopened while its work is in another job or marked not going ahead", error.message
    assert_raises(Job::UnknownCancelChoice) { as_business(@business) { make(g: 1).reload.cancel!(by: @owner, work: "maybe") } }

    cancelled = events("job_cancelled")
    assert_equal %w[rebook not_going_ahead], cancelled.first(2).map { _1.data["work"] }
    assert_nil cancelled.second.data["reason"], "the cancel reason stays internal"
    assert_equal [ { "name" => "Tree removal", "quantity" => "6", "of" => "10" } ], cancelled.second.data["items"]
    assert_equal "Six trees stay", cancelled.second.data["note"]
  end

  test "the quote closes once every line is done or not going ahead, and a reopened job takes it back" do
    approved_quote
    job = make(t: 10, g: 1)
    assert_not as_business(@business) { @quote.reload.closed? }
    complete(job)
    assert_equal [ 2, false ], as_business(@business) { [ @quote.reload.lines_finished_count, @quote.closed? ] }
    drop("s", note: "Keeping the shed")
    as_business(@business) do
      @quote.reload
      assert @quote.closed?
      assert @quote.approved?, "it stays approved underneath"
      assert_equal "closed", @quote.display_status
      assert_equal "Closed", @quote.client_state_label
      assert_equal "Approved", @quote.state_label, "the PDF keeps what was approved"
    end
    assert_equal 1, events("quote_closed").size

    # A closed quote still bills its completed work.
    invoice = as_business(@business) { Invoice.from_quote!(@quote.reload, by: @owner) }
    assert invoice.persisted?

    as_business(@business) { invoice.destroy! }
    as_business(@business) { job.reload.reopen! }
    assert_nil as_business(@business) { @quote.reload.closed_at }, "back to Approved"
    complete(job)
    assert as_business(@business) { @quote.reload.closed? }
    assert_equal 2, events("quote_closed").size

    as_business(@business) { @quote.reload.restore_work!("s", by: @owner) }
    assert_not as_business(@business) { @quote.reload.closed? }, "undoing reopens it"
  end

  test "a direct bill is done once it's sent; a draft is still to do, and voiding reopens the quote" do
    approved_quote(lines: [ { "key" => "m", "name" => "Mowing", "quantity" => "1", "unit_price" => "40" } ])
    invoice = as_business(@business) { Invoice.from_quote!(@quote.reload, by: @owner) }
    assert_equal [ [ :to_do, 1 ] ], states("m"), "the client sees a draft's work as to do"
    assert_equal invoice, parts("m").sole.draft, "staff see the draft"
    assert_not as_business(@business) { @quote.reload.closed? }
    as_business(@business) { invoice.reload.destroy! }
    invoice = as_business(@business) { Invoice.from_quote!(@quote.reload, by: @owner) }
    assert_empty events("quote_closed"), "drafts made and deleted close nothing"

    send!(invoice)
    assert_equal [ :billed ], states("m").map(&:first)
    assert as_business(@business) { @quote.reload.closed? }
    assert_equal 1, events("quote_closed").size

    as_business(@business) { invoice.reload.void!(reason: "Wrong client", by: @owner) }
    assert_equal [ [ :to_do, 1 ] ], states("m")
    assert_not as_business(@business) { @quote.reload.closed? }
  end

  test "billing a quote directly refreshes its progress once, not per line" do
    approved_quote(tax: nil, lines: (1..10).map { { "key" => "l#{_1}", "name" => "Line #{_1}", "quantity" => "2", "unit_price" => "10" } })
    refreshes = 0
    counting = Module.new { define_method(:refresh_progress!) { |**kw| (refreshes += 1) && super(**kw) } }
    Quote.prepend(counting)
    invoice = as_business(@business) { Invoice.from_quote!(@quote.reload, by: @owner) }
    assert_equal 0, refreshes, "a draft changes nothing"
    send!(invoice)
    assert_equal 1, refreshes, "sending refreshes once"
    counting.send(:define_method, :refresh_progress!) { |**kw| super(**kw) } # back to doing nothing extra
    queries = 0
    counter = ->(*, payload) { queries += 1 unless payload[:name] == "SCHEMA" }
    approved_quote(tax: nil, lines: (1..10).map { { "key" => "l#{_1}", "name" => "Line #{_1}", "quantity" => "2", "unit_price" => "10" } })
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { as_business(@business) { Invoice.from_quote!(@quote.reload, by: @owner) } }
    assert_operator queries, :<, 160, "10 direct lines took #{queries} queries"
  end

  test "a sent invoice being revised counts as the client has it, not its unsent edits" do
    approved_quote(tax: nil)
    job = complete(make(g: 1))
    invoice = as_business(@business) { Invoice.from_job!(job.reload, by: @owner) }
    send!(invoice)
    assert_equal 200_00, totals.billed
    as_business(@business) do
      invoice.reload.revise!(by: @owner)
      invoice.reload.line_items.find_by!(name: "Gutters").update!(unit_price: "999")
    end
    assert_equal 200_00, totals.billed, "still what was sent"
    assert_equal [ :billed ], states("g").map(&:first)
  end

  test "Billed is what the invoices charged; a discount staff gave on one is its own line, and the column adds up" do
    approved_quote # $1,700 + 10%
    job = complete(make(t: 10, g: 1, s: 1))
    invoice = as_business(@business) { Invoice.from_job!(job.reload, by: @owner) }
    as_business(@business) { invoice.reload.tap { _1.set_discount("amount", "100") }.save! }
    send!(invoice)
    assert_equal 1_760_00, invoice.reload.total_cents
    assert_equal [ 1_870_00, 1_760_00, 110_00, 0 ], [ totals.approved, totals.billed, totals.extra_discount, totals.still_expected ]
  end

  test "a line typed on an invoice is added work: it doesn't cover the work still to do (E)" do
    approved_quote # $1,700 + 10%
    invoice = as_business(@business) { Invoice.from_job!(complete(make(g: 1)).reload, by: @owner) }
    as_business(@business) do
      invoice.reload.line_items.build(key: "fee", name: "Dump fee", quantity: 1, taxable: true, position: 9).unit_price = "1500"
      invoice.save!
    end
    send!(invoice)
    assert_equal [ 1_870_00, 1_650_00, 1_870_00, 1_650_00 ], [ totals.billed, totals.added, totals.approved, totals.still_expected ], "trees and shed: $1,500 + 10%"
    typed = as_business(@business) { @quote.reload.progress.added.sole }
    assert_equal [ "Dump fee", nil, 1_650_00, invoice ], [ typed.line.name, typed.job, typed.billed_cents, typed.invoice ]
  end

  test "a line added on site and billed is added work too (E2)" do
    mulch = as_used("Extra mulch", "1500")
    approved_quote(lines: default_lines(as_used_row(mulch, "1500")))
    job = make(g: 1)
    as_business(@business) { job.reload.line_items.create!(name: "Extra mulch", catalog_item: mulch, quantity: 1, unit_price: "1500", position: 9) }
    complete(job)
    send!(as_business(@business) { Invoice.from_job!(job.reload, by: @owner) })
    assert_equal [ 1_870_00, 1_650_00, 1_650_00 ], [ totals.billed, totals.added, totals.still_expected ]
    assert_equal 1_650_00, as_business(@business) { @quote.reload.progress.added.sole.billed_cents }, "with its tax"
  end

  test "a discount staff put on an invoice line, or a typed negative line, is extra discount (D, K)" do
    approved_quote
    job = complete(make(t: 10, g: 1, s: 1))
    invoice = as_business(@business) { Invoice.from_job!(job.reload, by: @owner) }
    as_business(@business) do
      invoice.reload.line_items.find { _1.name == "Shed" }.tap { _1.set_discount("amount", "100") }.save!
      invoice.reload.save!
    end
    send!(invoice)
    assert_equal [ 1_760_00, 110_00, 0, 0 ], [ totals.billed, totals.extra_discount, totals.added, totals.still_expected ]
    assert as_business(@business) { @quote.reload.closed? }

    approved_quote
    job = complete(make(t: 10, g: 1, s: 1))
    invoice = as_business(@business) { Invoice.from_job!(job.reload, by: @owner) }
    as_business(@business) do
      invoice.reload.line_items.build(key: "gw", name: "Goodwill", quantity: 1, taxable: true, position: 9).unit_price = "-100"
      invoice.save!
    end
    send!(invoice)
    assert_equal [ 1_760_00, 110_00, 0, 0 ], [ totals.billed, totals.extra_discount, totals.added, totals.still_expected ]
  end

  test "a line discount carried over from the quote isn't extra (D2)" do
    approved_quote(lines: [ { "key" => "t", "name" => "Tree removal", "quantity" => "10", "unit_price" => "100", "discount_kind" => "amount", "discount_value" => "50" },
                            { "key" => "g", "name" => "Gutters", "quantity" => "1", "unit_price" => "200", "discount_kind" => "percent", "discount_value" => "10" } ])
    send!(as_business(@business) { Invoice.from_job!(complete(make(t: 10, g: 1)).reload, by: @owner) })
    assert_equal [ 1_243_00, 1_243_00, 0, 0 ], [ totals.approved, totals.billed, totals.extra_discount, totals.still_expected ]
  end

  # The reviewer's merged scenario (#571 + #572): a progress invoice's Left to bill is the quote
  # page's Still expected at every step, and the quote page's rows add up.
  test "one definition: Left to bill on a progress invoice is Still expected, step by step" do
    approved_quote(tax: "6.25", discount: "100", lines: [ { "key" => "a", "name" => "Panels", "quantity" => "4", "unit_price" => "250" },
                                                       { "key" => "b", "name" => "Brackets", "quantity" => "2", "unit_price" => "100" } ])
    j1 = make(a: 2)
    j2 = make(a: 1)
    early = as_business(@business) { WorkBilling.bill_progress!(j1.reload, by: @owner, percent: "50") }
    send!(early)
    check = lambda do |step|
      as_business(@business) do
        figures = @quote.reload.progress.totals
        summary = early.reload.progress_summary
        assert_equal figures.still_expected, summary[:left].cents, "#{step}: Left to bill is Still expected"
        assert_equal figures.billed, summary[:billed].cents, "#{step}: the same Billed so far"
        rows = figures.approved + figures.added - figures.not_going_ahead - figures.shortfall - figures.billed - figures.extra_discount
        assert_equal figures.still_expected, [ rows, 0 ].max, "#{step}: the quote page's rows add up"
        @quote.jobs.each { |job| assert_equal job.reload.totals.total.cents, job.total_cents, "#{step}: #{job.number}'s cached Value is current" }
        figures
      end
    end
    start = check.("50% progress on J1")
    assert_equal 1_168_75 - early.reload.total_cents, start.still_expected, "($1,200 - $100) + 6.25%, less the progress"

    drop("b")
    after_drop = check.("Brackets not going ahead")
    assert_operator after_drop.still_expected, :<, start.still_expected

    as_business(@business) { j2.reload.update!(tax_rate_list: [ Pricing::TaxRate.new(name: "State", percent: "9") ]) }
    taxed = check.("J2 taxed at 9%")
    assert_operator taxed.still_expected, :>, after_drop.still_expected, "J2's own tax counts"

    as_business(@business) { j1.reload.update!(line_items_attributes: [ { name: "Extra bracing", quantity: "1", unit_price: "80" } ]) }
    added = check.("$80 added on site to J1")
    assert_equal taxed.still_expected, added.still_expected, "#642 (D2): not billed until the client approves it"

    j3 = make(a: 1)
    [ j1, j2, j3 ].each { complete(_1) }
    check.("all completed")
    first = as_business(@business) { Invoice.from_job!(j1.reload, by: @owner, discount: "all") }
    as_business(@business) { first.reload.tap { _1.set_discount("amount", "20") }.save! }
    send!(first)
    check.("J1 billed with $20 off")
    [ j2, j3 ].each { |job| send!(as_business(@business) { Invoice.from_job!(job.reload, by: @owner, discount: "all") }) }
    done = check.("everything billed")
    assert_equal [ 0, true ], [ done.still_expected, done.extra_discount >= 20_00 ]
    assert as_business(@business) { @quote.reload.closed? }
  end

  test "a price raised on an invoice line is added work: it doesn't pay for work not done (J)" do
    approved_quote
    job = complete(make(g: 1))
    invoice = as_business(@business) { Invoice.from_job!(job.reload, by: @owner) }
    as_business(@business) { invoice.reload.line_items.sole.update!(unit_price: "2000"); invoice.reload.save! }
    send!(invoice)
    assert_equal [ 2_200_00, 1_650_00 ], [ totals.billed, totals.still_expected ], "the trees and shed are still expected"
  end

  # A quote with these tax rates ([[name, percent]]) and discount ([kind, value]).
  def quote_with(lines:, tax: [ [ "State", "10" ] ], discount: nil)
    @quote = as_business(@business) do
      client = Client.create!(display_name: "Pat Lee", contact_methods_attributes: [ { kind: "phone", value: "5550100100" } ], properties_attributes: [ { address_line1: "4 Oak Rd", billing: true } ])
      quote = Quote.start(client:, created_by: @owner)
      quote.tax_rate_list = tax.map { |name, percent| Pricing::TaxRate.new(name:, percent:) }
      quote.set_discount(*discount) if discount
      quote.sync_line_items(lines)
      quote.save!
      quote.mark_sent!(by: @owner, channel: "link")
      quote.record_response!(:approve, by: @owner, signer_name: "Pat Lee", message: "By phone")
      quote.reload
    end
  end

  def bill(job, discount: "all") = as_business(@business) { Invoice.from_job!(job.reload, by: @owner, discount:) }
  def progress_bill(source, percent: nil) = as_business(@business) { WorkBilling.bill_progress!(source.reload, by: @owner, percent:) }

  # The one definition's invariants: every sent progress invoice's Left to bill is Still expected
  # and its Billed so far the same; the quote page's rows add up; the jobs' cached Values are current.
  def check!(step)
    as_business(@business) do
      quote = @quote.reload
      figures = quote.progress.totals
      Invoice.where(quote_id: quote.id).or(Invoice.where(id: InvoiceJob.where(job_id: quote.jobs.ids).select(:invoice_id)))
             .where(kind: "progress").where.not(sent_at: nil).where.not(status: "void").find_each do |invoice|
        summary = invoice.progress_summary
        assert_equal [ figures.still_expected, figures.billed, figures.work_total ], [ summary[:left].cents, summary[:billed].cents, summary[:total].cents ], "#{step}: #{invoice.number}"
      end
      rows = figures.approved + figures.added - figures.not_going_ahead - figures.shortfall - figures.billed - figures.extra_discount
      assert_equal figures.still_expected, rows, "#{step}: the rows add up"
      shown = figures.approved + figures.changes - figures.not_going_ahead - figures.shortfall - figures.billed + figures.over_billed + figures.owed - figures.extra_discount
      assert_equal figures.still_expected, shown, "#{step}: the rows as shown add up"
      quote.jobs.each { |job| assert_equal Job.find(job.id).totals.total.cents, job.reload.total_cents, "#{step}: #{job.number}'s cached Value" }
      figures
    end
  end

  test "mixed and changed tax, percent quote discount, progress, billed out of order: it ends at exactly $0 (S1)" do
    [ [ "percent", "7.5" ], [ "amount", "150" ] ].each do |discount|
      quote_with(tax: [ [ "State", "6.25" ], [ "County", "1.5" ] ], discount:, lines: [
        { "key" => "t", "name" => "Trees", "quantity" => "7", "unit_price" => "133.37", "discount_kind" => "percent", "discount_value" => "12.5" },
        { "key" => "g", "name" => "Gutters", "quantity" => "3", "unit_price" => "41.11", "taxable" => "0" },
        { "key" => "s", "name" => "Shed", "quantity" => "2", "unit_price" => "517.03", "discount_kind" => "amount", "discount_value" => "33.33" } ])
      j1 = make(t: 3, g: 1)
      j2 = make(t: 4, s: 1)
      j3 = make(g: 2)
      send!(progress_bill(j1, percent: "33"))
      check!("33% progress")
      as_business(@business) { j2.reload.update!(tax_rate_list: [ Pricing::TaxRate.new(name: "State", percent: "9") ]) }
      check!("J2 retaxed")
      send!(progress_bill(j2, percent: "50"))
      as_business(@business) { j3.reload.update!(tax_rate_list: [ Pricing::TaxRate.new(name: "State", percent: "6.25") ]) }
      j4 = make(s: 1)
      check!("before billing")
      [ j3, j1, j2, j4 ].each { complete(_1) }
      [ j2, j3 ].each { send!(bill(_1)) }
      check!("two billed")
      [ j4, j1 ].each { send!(bill(_1)) }
      done = check!("all billed (#{discount.first})")
      assert_equal 0, done.still_expected, "a fully billed quote leaves nothing expected"
      assert_equal done.billed, done.work_total
      assert as_business(@business) { @quote.reload.closed? }
    end
  end

  test "over-billing no work can take isn't netted against what's still due (S5)" do
    quote_with(lines: [ { "key" => "t", "name" => "Tree removal", "quantity" => "10", "unit_price" => "100" },
                        { "key" => "g", "name" => "Gutters", "quantity" => "1", "unit_price" => "200", "taxable" => "0" },
                        { "key" => "s", "name" => "Shed", "quantity" => "1", "unit_price" => "500" } ])
    send!(progress_bill(@quote, percent: "50"))
    send!(bill(complete(make(t: 10))))
    drop("s", note: "keep the shed")
    figures = check!("shed dropped after progress")
    assert_equal [ 100_00, 275_00 ], [ figures.still_expected, figures.over_billed ], "the gutters' untaxed $100 can't take the shed's taxed progress"
    assert_equal 0, figures.changes, "nothing was added: over-billing has its own row"
    summary = as_business(@business) { Invoice.where(kind: "progress").find_by!(quote_id: @quote.id).progress_summary }
    assert_equal [ -550_00, 275_00 ], [ summary[:changes].cents, summary[:over_billed].cents ], "the progress invoice: the shed off, over-billing apart"
    gutters = bill(complete(make(g: 1)))
    send!(gutters)
    figures = check!("gutters billed")
    assert_equal [ 0, 275_00, 100_00 ], [ figures.still_expected, figures.owed, gutters.reload.total_cents ], "told $100, charged $100"
    assert_equal [ 0, 0 ], [ figures.changes, figures.over_billed ], "what's owed back has its own row"
  end

  test "a line typed on an invoice keeps its tax in the list when credits exceed the charge (S5b)" do
    quote_with(lines: [ { "key" => "t", "name" => "Tree removal", "quantity" => "10", "unit_price" => "100" } ])
    send!(progress_bill(@quote))
    invoice = as_business(@business) { Invoice.from_quote!(@quote.reload, by: @owner) }
    as_business(@business) do
      invoice.reload.line_items.build(key: "fee", name: "Dump fee", quantity: 1, taxable: true, position: 9).unit_price = "40"
      invoice.save!
    end
    send!(invoice)
    assert_equal 44_00, as_business(@business) { @quote.reload.progress.added.sole.billed_cents }
    figures = check!("typed line under credits")
    assert_equal 44_00, figures.changes, "the typed line is the only change"
  end

  test "a line added on site takes none of its job's share of the quote's discount (ADR 0031)" do
    stumps = as_used("Stump grinding", "75")
    quote_with(discount: [ "amount", "50" ], lines: [ { "key" => "t", "name" => "Trees", "quantity" => "10", "unit_price" => "100" }, as_used_row(stumps, "75") ])
    job = make(t: 10)
    before = as_business(@business) { job.reload.totals.total.cents }
    as_business(@business) { job.reload.update!(line_items_attributes: [ { name: "Stump grinding", catalog_item_uid: stumps.uid, quantity: "2", unit_price: "75" } ]) }
    assert_equal before + 165_00, as_business(@business) { job.reload.totals.total.cents }, "$150 + 10%, no discount taken"
    check!("site line")
  end

  test "Billed $X of $Y: both with tax, after the line's part of the quote's discount" do
    quote_with(discount: [ "amount", "170" ], lines: [ { "key" => "t", "name" => "Trees", "quantity" => "10", "unit_price" => "100" },
                                                     { "key" => "s", "name" => "Shed", "quantity" => "1", "unit_price" => "700" } ])
    early = progress_bill(make(t: 10))
    send!(early)
    row = as_business(@business) { @quote.reload.progress.rows.first }
    assert_equal [ early.reload.total_cents, 990_00 ], [ row.progress_cents, row.value_cents ], "($1,000 - its $100 of the discount) + 10%"
  end

  test "a progress invoice's stored PDF follows where the work stands" do
    quote_with(lines: [ { "key" => "t", "name" => "Trees", "quantity" => "10", "unit_price" => "100" }, { "key" => "s", "name" => "Shed", "quantity" => "1", "unit_price" => "500" } ])
    job = make(t: 10)
    early = progress_bill(job, percent: "50")
    send!(early)
    before = as_business(@business) { early.reload.pdf_fingerprint }
    drop("s")
    assert_not_equal before, as_business(@business) { early.reload.pdf_fingerprint }
    assert as_business(@business) { early.reload.pdf_fingerprint.start_with?("#{Invoice::PDF_VERSION}:") }
  end

  test "progress and its final bill: Billed is what the two charged, with the quote's discount and tax" do
    approved_quote(discount: "170") # $1,530 + 10%
    job = make(t: 10, g: 1, s: 1)
    early = as_business(@business) { WorkBilling.bill_progress!(job.reload, by: @owner) }
    as_business(@business) { early.reload.line_items.each { _1.update!(quantity: 1, unit_price: (_1.name == "Tree removal" ? "500" : "0")) } }
    send!(early)
    assert_equal 550_00, totals.billed, "progress charged with its tax"
    assert_equal 1_683_00 - 550_00, totals.still_expected
    complete(job)
    final = as_business(@business) { Invoice.from_job!(job.reload, by: @owner, discount: "all") }
    send!(final)
    assert_equal early.reload.total_cents + final.reload.total_cents, totals.billed
    assert_equal [ 1_683_00, 1_683_00, 0, 0 ], [ totals.approved, totals.billed, totals.extra_discount, totals.still_expected ]
  end

  test "the timeline records jobs made and cancelled, work dropped and undone, and the quote closing" do
    approved_quote
    job = make(t: 4, g: 1)
    made = events("job_created").sole
    assert_equal [ { "name" => "Tree removal", "quantity" => "4", "of" => "10" }, { "name" => "Gutters", "quantity" => "1" } ], made.data["items"]
    assert_equal job, as_business(@business) { made.subject }
    drop("s", note: "Not this year")
    assert_equal [ [ { "name" => "Shed", "quantity" => "1" } ], "Not this year" ], events("work_not_going_ahead").sole.data.values_at("items", "note")
    as_business(@business) { @quote.reload.restore_work!("s", by: @owner) }
    assert_equal [ { "name" => "Shed", "quantity" => "1" } ], events("work_back_to_do").sole.data["items"]
    assert_equal @owner, as_business(@business) { events("work_back_to_do").sole.user }
  end

  test "recurring quotes don't show this progress or close (JOB-10's series view does)" do
    approved_quote
    as_business(@business) do
      @quote.define_singleton_method(:recurring?) { true }
      assert_not @quote.shows_progress?
      assert_raises(Quote::WorkRefused) { @quote.drop_work!("s", by: @owner) }
    end
  end

  test "erasing the client scrubs the Not going ahead notes" do
    approved_quote
    drop("s", note: "Pat Lee is keeping the shed")
    as_business(@business) { ClientErasure.new(@quote.client.reload, by: @owner).erase! }
    assert_no_match "Pat", line("s").not_going_ahead_note.to_s
  end

  test "the PDF stays as approved: no progress on it" do
    approved_quote
    drop("s", note: "Keeping the shed")
    html = as_business(@business) { @quote.reload.pdf_html }
    assert_no_match "Keeping the shed", html
    assert_no_match "Not going ahead", html
    assert_no_match "Still expected", html
  end
end
