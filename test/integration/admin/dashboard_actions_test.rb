require "test_helper"

# INS-01: the action dashboard: each group's inclusion rules and order, today's visits by
# person, the month's summary, role routing and tenancy.
class Admin::DashboardActionsTest < ActionDispatch::IntegrationTest
  setup do
    @business = businesses(:one)
    @business.update!(timezone: "America/New_York", onboarded_at: Time.current)
    @owner = users(:one)
    @today = @business.today
    sign_in @owner
    post switch_admin_business_path, params: { business: @business.uid }
  end

  def client(name) = Client.create!(display_name: name, contact_methods_attributes: [ { kind: "phone", value: "555010#{name.length.to_s.rjust(2, "0")}00" } ])

  def quote(client, status:, sent: nil)
    Quote.start(client:).tap do |quote|
      quote.sync_line_items([ { "key" => "a", "name" => "Work", "quantity" => "1", "unit_price" => "100" } ])
      quote.save!
      quote.update_columns(status:, sent_at: sent)
    end
  end

  test "each group lists only what needs doing, oldest first, with counts and links" do
    as_business(@business) do
      @maria, @sam = client("Maria Lopez"), client("Sam Okafor")
      ServiceRequest.create!(client: @maria, source: "form", description: "Leaves")
      ServiceRequest.create!(client: @sam, source: "form", description: "Old one").update_columns(status: "archived")
      @changes = quote(@maria, status: "changes_requested")
      @old_sent = quote(@maria, status: "sent", sent: 10.days.ago)
      @new_sent = quote(@sam, status: "sent", sent: 1.day.ago)
      @expired = quote(@sam, status: "sent", sent: 60.days.ago).tap { _1.update_columns(expires_on: @today - 1) }
      quote(@sam, status: "sent", sent: 2.days.ago).update_columns(archived_at: Time.current)
      quote(@sam, status: "draft")
      @unscheduled = Job.create!(client: @maria, title: "Gutters")
      @done = Job.create!(client: @sam, title: "Aeration").tap { _1.complete!(by: @owner) }
      billed = Job.create!(client: @sam, title: "Billed", line_items_attributes: [ { name: "Billed", quantity: 1, unit_price: "50" } ]).tap { _1.complete!(by: @owner) }
      Invoice.from_job!(billed).update_columns(status: "sent", sent_at: 1.day.ago)
      voided = Job.create!(client: @sam, title: "Voided bill", line_items_attributes: [ { name: "Voided", quantity: 1, unit_price: "50" } ]).tap { _1.complete!(by: @owner) }
      Invoice.from_job!(voided).update_columns(status: "void", sent_at: 1.day.ago)
      @drafted = Job.create!(client: @sam, title: "Draft only", line_items_attributes: [ { name: "Draft", quantity: 1, unit_price: "50" } ]).tap { _1.complete!(by: @owner) }
      Invoice.from_job!(@drafted)
      @late = Invoice.start(client: @maria).tap { _1.update_columns(status: "sent", sent_at: 1.month.ago, issued_on: @today - 40, due_on: @today - 10, total_cents: 5_000) }
      Invoice.start(client: @sam).tap { _1.update_columns(status: "sent", sent_at: 1.day.ago, issued_on: @today, due_on: @today + 10, total_cents: 5_000) }
      Invoice.start(client: @sam).tap { _1.update_columns(status: "paid", sent_at: 1.month.ago, issued_on: @today - 40, due_on: @today - 10) }
    end

    get admin_root_path
    assert_response :success
    assert_select "#group-new_requests li", 1
    assert_select "#group-changes_requested li", /#{@changes.number}/
    assert_select "#group-awaiting_answer li", 2
    assert_select "#group-awaiting_answer", text: /#{@expired.number}/, count: 0
    assert_select "#group-awaiting_answer li:first-child", /#{@old_sent.number}.*Sent 10 days ago/m
    assert_select "#group-awaiting_answer a[href=?]", admin_quotes_path(filter: "awaiting")
    assert_select "#group-to_schedule li", /#{@unscheduled.number}/
    assert_select "#group-to_invoice li", 3
    assert_select "#group-to_invoice", /#{@done.number}.*#{@drafted.number}/m
    assert_select "#group-to_invoice a[href=?]", admin_jobs_path(filter: "to_invoice")
    assert_select "#group-to_invoice", text: /Billed/, count: 0
    assert_select "#group-overdue li", 1
    assert_select "#group-overdue li", /#{@late.number}.*\$50\.00, 10 days late/m
  end

  test "groups show the top five and a count; empty groups collapse and an empty dashboard says what's next" do
    get admin_root_path
    assert_select "[id^=group-]", 0
    assert_select ".empty-state, [class*=empty]", /all caught up/
    assert_select "a[href=?]", new_admin_quote_path, /New quote/
    as_business(@business) { maria = client("Maria Lopez"); 7.times { |i| quote(maria, status: "sent", sent: (i + 1).days.ago) } }
    get admin_root_path
    assert_select "#group-awaiting_answer li", 5
    assert_select "#group-awaiting_answer a", /See all 7/
    assert_select "[id^=group-]", 1
  end

  test "today's visits, by the people on them; the month's quotes sent, approval rate and payments" do
    tech = users(:two)
    BusinessUser.find_or_create_by!(user: tech, business: @business) { _1.role = "technician"; _1.active = true }
    as_business(@business) do
      maria = client("Maria Lopez")
      job = Job.create!(client: maria, title: "Mowing")
      job.visits.new(scheduled_on: @today, timing: "anytime", assignee_ids: [ tech.id ]).schedule!(by: @owner, notify_client: false)
      job.visits.new(scheduled_on: @today, timing: "anytime").schedule!(by: @owner, notify_client: false)
      job.visits.new(scheduled_on: @today + 1, timing: "anytime", assignee_ids: [ tech.id ]).schedule!(by: @owner, notify_client: false)

      2.times do
        q = quote(maria, status: "draft")
        q.mark_sent!(by: @owner, channel: "link")
      end
      first, second = Quote.where(status: "sent").order(:id).to_a
      first.record_response!(:approve, by: @owner, signer_name: "Maria", message: "Phone")
      second.record_response!(:decline, by: @owner, message: "No")
      third = quote(maria, status: "draft")
      third.mark_sent!(by: @owner, channel: "link")
      third.record_response!(:decline, by: @owner, message: "Too much")
      third.revise!(by: @owner)
      third.mark_sent!(by: @owner, channel: "link")
      third.record_response!(:approve, by: @owner, signer_name: "Maria", message: "Phone")
      invoice = Invoice.start(client: maria)
      invoice.sync_line_items([ { "key" => "a", "name" => "Work", "quantity" => "1", "unit_price" => "300" } ])
      invoice.update!(tax_rates: [])
      invoice.record_payment!(by: @owner, amount: "120", received_on: @today, payment_method: "cash")
    end
    get admin_root_path
    assert_select "#todays-visits", /2 visits/
    assert_select "#todays-visits section", 2
    assert_select "#todays-visits section:first-child h3", tech.full_name
    assert_select "#todays-visits section:last-child h3", "Not assigned"
    assert_select "#month-summary", /Clients served\s*1\s*Of your 10 free clients this month · resets.*Approval rate\s*67%.*Payments received\s*\$120\.00/m
  end

  test "technicians land on their day; another business's work never shows" do
    sign_out :user
    tech = member_with_role("technician", business: @business)
    sign_in tech
    post switch_admin_business_path, params: { business: @business.uid }
    get admin_root_path
    assert_redirected_to admin_my_day_path

    sign_in @owner
    post switch_admin_business_path, params: { business: @business.uid }
    as_business(businesses(:two)) do
      theirs = client("Theirs Inc")
      quote(theirs, status: "changes_requested")
      Invoice.start(client: theirs).tap { _1.update_columns(status: "sent", sent_at: 1.month.ago, issued_on: @today - 40, due_on: @today - 10, total_cents: 900_00) }
      Job.create!(client: theirs, title: "Theirs").visits.new(scheduled_on: @today, timing: "anytime").schedule!(by: nil, notify_client: false)
    end
    get admin_root_path
    assert_select "[id^=group-]", 0
    assert_select "#todays-visits", /0 visits/
    assert_no_match "Theirs Inc", response.body

    sign_out :user
    admin = member_with_role("admin", business: @business)
    sign_in admin
    post switch_admin_business_path, params: { business: @business.uid }
    get admin_root_path
    assert_response :success
    assert_select "#month-summary"
  end

  test "a busy business's dashboard takes a fixed number of queries" do
    count = lambda do
      queries = 0
      callback = ->(*, payload) { queries += 1 unless payload[:name] == "SCHEMA" || payload[:cached] }
      ActiveSupport::Notifications.subscribed(callback, "sql.active_record") { get admin_root_path }
      queries
    end
    as_business(@business) { maria = client("Maria Lopez"); 3.times { |i| quote(maria, status: "sent", sent: (i + 1).days.ago) } }
    few = count.call
    as_business(@business) do
      sam = client("Sam Okafor")
      20.times { |i| quote(sam, status: "sent", sent: (i + 1).days.ago) }
      10.times { |i| Job.create!(client: sam, title: "Job #{i}").visits.new(scheduled_on: @today, timing: "exact", start_time: format("%02d:00", 8 + (i % 8)), duration_minutes: 60, assignee_ids: [ @owner.id ]).schedule!(by: @owner, notify_client: false) }
    end
    assert_operator count.call, :<=, few + 6, "more records mustn't mean more queries"
  end

  test "JOB-09: the Work not booked group takes a fixed number of queries however many quotes have work to do" do
    count = lambda do
      queries = 0
      callback = ->(*, payload) { queries += 1 unless payload[:name] == "SCHEMA" || payload[:cached] }
      ActiveSupport::Notifications.subscribed(callback, "sql.active_record") { get admin_root_path }
      queries
    end
    as_business(@business) { quote(client("Maria Lopez"), status: "approved") }
    get admin_root_path
    assert_select "#group-work_not_booked li", 1
    few = count.call
    as_business(@business) do
      sam = client("Sam Okafor")
      15.times { quote(sam, status: "approved") }
    end
    get admin_root_path
    assert_select "#group-work_not_booked h2", "Work not booked (16)" # PLT-23: the parentheses are for screen readers
    assert_operator count.call, :<=, few + 2, "more quotes with work to do mustn't mean more queries"
  end

  test "JOB-09: approved work no job has taken shows as Work not booked" do
    as_business(@business) do
      @maria = client("Maria Lopez")
      @open = quote(@maria, status: "approved")
      @taken = quote(@maria, status: "approved").tap { |q| Job.from_quote!(q) }
    end
    get admin_root_path
    assert_select "#group-work_not_booked h2", "Work not booked (1)"
    assert_select "#group-work_not_booked li", /#{@open.number}.*Maria Lopez.*1 service to book/m
  end

  test "#649: booked visits no one is on, from today, are counted and open the calendar's Not assigned on the first date" do
    as_business(@business) do
      maria = client("Maria Lopez")
      job = Job.create!(client: maria, title: "Pool service")
      book = ->(on, crew = []) { job.visits.new(scheduled_on: on, timing: "anytime", assignee_ids: crew).tap { _1.schedule!(by: @owner, notify_client: false) } }
      book.(@today + 3)
      book.(@today + 10)
      book.(@today + 1, [ @owner.id ])
      book.(@today + 5).cancel!(by: @owner)
      book.(@today + 2).tap { _1.update_columns(scheduled_on: @today - 2) } # past: not counted
    end
    get admin_root_path
    assert_select "#group-unassigned_visits h2", "Visits with no one assigned (2)"
    assert_select "#group-unassigned_visits li", 2
    assert_select "#group-unassigned_visits li:first-child", /Pool service.*Maria Lopez/m
    assert_select "#group-unassigned_visits a.card-link[href=?]", admin_schedule_path(member: "unassigned", date: (@today + 3).iso8601)
  end
end
