# NTF-09: what a client with no email knows about a visit from our texts (texted), and when staff made a
# change they should hear about (text_wanted_at). texts_notice_on: the last day the office was emailed the list.
class AddVisitTexts < ActiveRecord::Migration[8.1]
  def up
    change_table :visits, bulk: true do |t|
      t.jsonb :texted
      t.datetime :text_wanted_at
      t.index %i[business_id scheduled_on], where: "text_wanted_at IS NOT NULL", name: "index_visits_awaiting_text"
    end
    add_column :businesses, :texts_notice_on, :date
    remove_check_constraint :visit_events, "kind IN ('scheduled', 'rescheduled', 'reassigned', 'updated', 'cancelled', 'restored', 'started', 'completed', 'reopened', 'on_the_way', 'reschedule_asked')", name: "visit_events_kind"
    add_check_constraint :visit_events, "kind IN ('scheduled', 'rescheduled', 'reassigned', 'updated', 'cancelled', 'restored', 'started', 'completed', 'reopened', 'on_the_way', 'reschedule_asked', 'text_opened')", name: "visit_events_kind"
    # Visits booked before this: what the client was taken to know, so moving or cancelling one is news of that.
    execute "UPDATE visits SET texted = client_told WHERE client_told IS NOT NULL"
  end

  def down
    execute "DELETE FROM visit_events WHERE kind = 'text_opened'"
    remove_check_constraint :visit_events, name: "visit_events_kind"
    add_check_constraint :visit_events, "kind IN ('scheduled', 'rescheduled', 'reassigned', 'updated', 'cancelled', 'restored', 'started', 'completed', 'reopened', 'on_the_way', 'reschedule_asked')", name: "visit_events_kind"
    remove_column :businesses, :texts_notice_on
    change_table(:visits, bulk: true) { _1.remove :texted, :text_wanted_at }
  end
end
