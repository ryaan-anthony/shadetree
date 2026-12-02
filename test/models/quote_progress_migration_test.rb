require "test_helper"
require Rails.root.join("db/migrate/20261202090000_add_quote_progress.rb").to_s

# QTE-09's backfill on existing data: "2 of 3 done" and Closed come out as the app works them out
# (a completed job's work and a sent direct bill are done; an open job, a cancelled job's work and
# a draft direct bill aren't; a quantity-0 line isn't work), a closed quote takes its last job's
# completion time, and running it again changes nothing.
class QuoteProgressMigrationTest < ActiveSupport::TestCase
  LINES = [ { "key" => "a", "name" => "A", "quantity" => "2", "unit_price" => "10" }, { "key" => "b", "name" => "B", "quantity" => "1", "unit_price" => "10" } ].freeze

  setup do
    @business = businesses(:one)
    @owner = users(:one)
    @business.update!(auto_create_jobs: false)
  end

  def quote(lines = LINES)
    as_business(@business) do
      client = Client.create!(display_name: "Mig #{SecureRandom.hex(3)}", contact_methods_attributes: [ { kind: "phone", value: "5550100100" } ])
      quote = Quote.start(client:, created_by: @owner)
      quote.sync_line_items(lines)
      quote.save!
      quote.mark_sent!(by: @owner, channel: "link")
      quote.record_response!(:approve, by: @owner, signer_name: "Pat", message: "By phone")
      quote.reload
    end
  end

  def job(quote, picks) = as_business(@business) { Job.from_quote!(quote.reload, by: @owner, picks: picks.to_h { [ quote.line_items.find_by!(key: _1).id, _2 ] }) }
  def state(quotes) = as_business(@business) { Quote.where(id: quotes.map(&:id)).order(:id).pluck(:id, :lines_finished_count, :closed_at) }
  def backfill = ActiveRecord::Migration.suppress_messages { AddQuoteProgress.new.send(:backfill) }

  test "the backfill matches what the app works out, and a re-run changes nothing" do
    closed = quote
    as_business(@business) { job(closed, "a" => "2", "b" => "1").reload.complete!(by: @owner) }
    partly = quote
    as_business(@business) { job(partly, "a" => "2").reload.complete!(by: @owner) }
    open_job = quote
    job(open_job, "a" => "2", "b" => "1")
    draft = quote
    as_business(@business) { Invoice.from_quote!(draft.reload, by: @owner) }
    billed = quote
    as_business(@business) { Invoice.from_quote!(billed.reload, by: @owner).mark_sent!(by: @owner, channel: "link") }
    cancelled = quote
    as_business(@business) { job(cancelled, "a" => "2", "b" => "1").reload.cancel!(by: @owner) }
    zero = quote([ *LINES, { "key" => "z", "name" => "Z", "quantity" => "0", "unit_price" => "10" } ])
    as_business(@business) { job(zero, "a" => "2", "b" => "1").reload.complete!(by: @owner) }
    short = quote
    as_business(@business) { job(short, "a" => "2", "b" => "1").tap { |j| j.reload.complete!(by: @owner, done: { j.line_items.find_by!(name: "A").id => "1" }) } }
    quotes = [ closed, partly, open_job, draft, billed, cancelled, zero, short ]

    app = state(quotes)
    assert_equal [ 2, 1, 0, 0, 2, 0, 2, 2 ], app.map(&:second)
    assert_equal [ true, false, false, false, true, false, true, true ], app.map { _1.third.present? }

    as_business(@business) { Quote.where(id: quotes.map(&:id)).update_all(lines_finished_count: 0, closed_at: nil) }
    backfill
    after = state(quotes)
    assert_equal app.map(&:second), after.map(&:second)
    assert_equal app.map { _1.third.present? }, after.map { _1.third.present? }
    completed = as_business(@business) { Job.where(quote_id: closed.id).maximum(:completed_at) }
    assert_in_delta completed, after.first.third, 1, "closed at its last job's completion"

    backfill
    assert_equal after, state(quotes), "a re-run changes nothing"
  end
end
