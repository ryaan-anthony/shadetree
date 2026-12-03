# #584: "Ask to reschedule" (a visit booked when the business is closed) is in the visit's history.
class AddRescheduleAskedToVisitEvents < ActiveRecord::Migration[8.1]
  KINDS = %w[scheduled rescheduled reassigned updated cancelled restored started completed reopened on_the_way].freeze

  def change
    remove_check_constraint :visit_events, "kind IN (#{KINDS.map { "'#{_1}'" }.join(", ")})", name: "visit_events_kind"
    add_check_constraint :visit_events, "kind IN (#{(KINDS + [ "reschedule_asked" ]).map { "'#{_1}'" }.join(", ")})", name: "visit_events_kind"
  end
end
