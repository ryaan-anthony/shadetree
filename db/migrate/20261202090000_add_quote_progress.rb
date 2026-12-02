# QTE-09: quote progress for clients.
#
# - quote_line_items.not_going_ahead_quantity: work staff marked "Not going ahead" (with an
#   optional note the client sees). It isn't to do, so JOB-09's check now counts it beside the
#   claims: claimed + not going ahead never passes the line's quantity, so dropped work can't be
#   booked and a job reopening onto it is refused.
# - quotes.closed_at: an approved quote closes once every line is done or not going ahead, and
#   reopens (back to Approved) when that stops being true. It stays approved underneath, so
#   billing, deposits and the approved PDF carry on as before.
# - quotes.lines_finished_count: "2 of 3 done" on the list without loading every quote's work.
class AddQuoteProgress < ActiveRecord::Migration[8.1]
  def up
    add_column :quote_line_items, :not_going_ahead_quantity, :decimal, precision: 12, scale: 4, default: 0, null: false
    add_column :quote_line_items, :not_going_ahead_note, :text
    add_column :quotes, :closed_at, :datetime
    add_column :quotes, :lines_finished_count, :integer, default: 0, null: false

    remove_check_constraint :quote_line_items, name: "quote_lines_claims_within_quantity"
    add_check_constraint :quote_line_items,
                         "claimed_quantity >= 0 AND not_going_ahead_quantity >= 0 AND claimed_quantity + not_going_ahead_quantity <= quantity",
                         name: "quote_lines_claims_within_quantity"
    add_check_constraint :quote_line_items, "char_length(not_going_ahead_note) <= 500", name: "quote_lines_not_going_ahead_note_length"

    backfill
  end

  def down
    remove_check_constraint :quote_line_items, name: "quote_lines_not_going_ahead_note_length"
    remove_check_constraint :quote_line_items, name: "quote_lines_claims_within_quantity"
    # Dropped work becomes to do again: the old check only counts claims.
    add_check_constraint :quote_line_items, "claimed_quantity >= 0 AND claimed_quantity <= quantity", name: "quote_lines_claims_within_quantity"
    remove_column :quotes, :lines_finished_count
    remove_column :quotes, :closed_at
    remove_column :quote_line_items, :not_going_ahead_note
    remove_column :quote_line_items, :not_going_ahead_quantity
  end

  private

  # A line is finished when nothing of it is to do and no open job holds any of it (completed jobs
  # and direct bills are done). Nothing was marked not going ahead before this migration.
  def backfill
    execute <<~SQL.squish
      UPDATE quotes SET lines_finished_count = finished.count
      FROM (
        SELECT quote_line_items.quote_id, COUNT(*) AS count FROM quote_line_items
        WHERE quote_line_items.claimed_quantity >= quote_line_items.quantity
          AND NOT EXISTS (SELECT 1 FROM job_claims JOIN jobs ON jobs.id = job_claims.job_id
                          WHERE job_claims.quote_line_item_id = quote_line_items.id
                            AND jobs.status IN ('unscheduled', 'scheduled', 'in_progress'))
        GROUP BY quote_line_items.quote_id
      ) finished
      WHERE quotes.id = finished.quote_id AND quotes.status = 'approved'
    SQL
    execute <<~SQL.squish
      UPDATE quotes SET closed_at = CURRENT_TIMESTAMP
      WHERE quotes.status = 'approved' AND quotes.lines_finished_count > 0
        AND quotes.lines_finished_count = (SELECT COUNT(*) FROM quote_line_items WHERE quote_line_items.quote_id = quotes.id)
    SQL
  end
end
