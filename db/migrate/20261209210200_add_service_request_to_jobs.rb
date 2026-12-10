# #621 (review MF1): with Quotes off, a request becomes a job directly. The job remembers its
# request, and the request gets a status for it ("Job made"), as "Quoted" marks one quoted.
class AddServiceRequestToJobs < ActiveRecord::Migration[8.1]
  def up
    add_reference :jobs, :service_request, foreign_key: { on_delete: :nullify }, index: true
    remove_check_constraint :service_requests, name: "service_requests_status"
    add_check_constraint :service_requests, "status IN ('new', 'in_progress', 'quoted', 'job_created', 'archived')", name: "service_requests_status"
  end

  def down
    execute "UPDATE service_requests SET status = 'in_progress' WHERE status = 'job_created'"
    remove_check_constraint :service_requests, name: "service_requests_status"
    add_check_constraint :service_requests, "status IN ('new', 'in_progress', 'quoted', 'archived')", name: "service_requests_status"
    remove_reference :jobs, :service_request, foreign_key: true, index: true
  end
end
