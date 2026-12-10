# #625: a request whose photos didn't all fit the business's storage says so in its history, so
# staff know to ask for them.
class AddPhotosLeftOutToRequestEvents < ActiveRecord::Migration[8.1]
  KINDS = %w[assigned reassigned rescheduled updated unassigned ended done passed_back].freeze

  def up
    remove_check_constraint :service_request_events, name: "service_request_events_kind"
    add_check_constraint :service_request_events, "kind IN (#{(KINDS + %w[photos_left_out]).map { "'#{_1}'" }.join(", ")})", name: "service_request_events_kind"
  end

  def down
    execute "DELETE FROM service_request_events WHERE kind = 'photos_left_out'"
    remove_check_constraint :service_request_events, name: "service_request_events_kind"
    add_check_constraint :service_request_events, "kind IN (#{KINDS.map { "'#{_1}'" }.join(", ")})", name: "service_request_events_kind"
  end
end
