require "test_helper"

# NTF-09: the texts waiting to go from the business's own phones, for clients with a phone and no email.
class Admin::TextsToSendTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    travel_to Time.utc(2027, 1, 11, 15) # Monday, 10 am in New York
    @business = businesses(:one)
    @business.update!(email: "office@example.com", timezone: "America/New_York")
    @owner = users(:one)
    within do
      @maria = Client.create!(display_name: "Maria Lopez", contact_methods_attributes: [ { kind: "phone", value: "(512) 555-0100" } ])
      @job = Job.create!(client: @maria, title: "Spring cleanup")
    end
    sign_in @owner
    post switch_admin_business_path, params: { business: @business.uid }
  end

  test "booking a visit offers the text on the job's page, and opening it records who and takes it off" do
    assert_no_enqueued_emails { book_by_form(Date.new(2027, 1, 20)) }
    follow_redirect!
    assert_select "#text-offer", /Hi Maria, it's .+ from #{Regexp.escape(@business.name)}\. You're booked for Wed, Jan 20, 8-10 am\./

    post admin_open_text_to_send_path("client-#{@maria.uid}"), params: { job: @job.uid }
    assert_redirected_to admin_job_path(@job)
    follow_redirect!
    href = css_select("#ready-text a[data-open-text-target=link]").sole["href"]
    assert href.start_with?("sms:+15125550100?&body=")
    body = URI.decode_uri_component(href.split("body=").last)
    url = within { client_link_url(ClientLink.active.find_by!(linkable: visit).token) }
    assert_match(/You're booked for Wed, Jan 20, 8-10 am\. Details: #{Regexp.escape(url)}\z/, body)
    within { assert_equal [ "text_opened", @owner.id, "scheduled" ], visit.events.order(:id).last.then { [ _1.kind, _1.user_id, _1.data["text"] ] } }

    get admin_job_path(@job)
    assert_select "#text-offer", 0
    assert_match "Booking opened as a text", response.body
  end

  test "several visits are one text, a move says the new time, and a change undone is none" do
    a = book(Date.new(2027, 1, 20))
    b = book(Date.new(2027, 1, 21))
    within do
      assert_equal [ "scheduled", 2 ], waiting.visit_changes.sole.then { [ _1.kind, _1.visits.size ] }
      waiting.visit_changes.sole.open!(by: @owner)
      assert_empty waiting.visit_changes

      a.reload.reschedule!({ scheduled_on: Date.new(2027, 1, 22) }, by: @owner)
      assert_match "Your visit is now Fri, Jan 22, 8-10 am.", waiting.visit_changes.sole.message(by: @owner)
      a.reload.reschedule!({ scheduled_on: Date.new(2027, 1, 20) }, by: @owner)
      assert_empty waiting.visit_changes, "back where it was"

      b.reload.cancel!(by: @owner)
      assert_match "Your visit on Thu, Jan 21, 8-10 am is cancelled.", waiting.visit_changes.sole.message(by: @owner)
      a.reload.reschedule!({ scheduled_on: Date.new(2027, 1, 22) }, by: @owner)
      text = waiting.visit_changes.sole
      assert_match "Your visits have changed: Thu, Jan 21, 8-10 am (cancelled); Fri, Jan 22, 8-10 am.", text.message(by: @owner)
      assert_nil text.linked
    end
  end

  test "nothing is offered when staff chose not to tell them, for a client with an email, or one marked Don't text" do
    book(Date.new(2027, 1, 20), notify: false)
    within { assert_empty waiting.visit_changes }
    visit_for_emailed = within do
      client = Client.create!(display_name: "Ana", contact_methods_attributes: [ { kind: "phone", value: "5125550111" }, { kind: "email", value: "ana@example.com" } ])
      Job.create!(client:, title: "Mowing").visits.new(scheduled_on: Date.new(2027, 1, 12), timing: "anytime").tap { _1.schedule!(by: @owner) }
    end
    within { assert_empty waiting.waiting, visit_for_emailed.uid }

    book(Date.new(2027, 1, 12))
    within do
      assert waiting.any?
      @maria.update!(no_texts: true)
      assert_empty waiting.waiting
    end
  end

  test "tomorrow's visit is a reminder, once, and not on the day it was texted about" do
    visit = book(Date.new(2027, 1, 12), notify: false)
    get admin_texts_to_send_path
    assert_select "#text-visit-#{visit.uid}", /Maria Lopez.*Spring cleanup, 8–10 am/m
    post admin_open_text_to_send_path("visit-#{visit.uid}")
    follow_redirect!
    assert_select "#ready-text", /A reminder of your visit tomorrow, Tue, Jan 12, 8-10 am\./
    assert_select "#text-visit-#{visit.uid}", 0
    assert_select "#opened-today #text-visit-#{visit.uid}-opened"

    post admin_open_text_to_send_path("visit-#{visit.uid}") # again
    follow_redirect!
    assert_select "#ready-text"
    within { assert_equal 2, visit.events.where(kind: "text_opened").count }

    other = book(Date.new(2027, 1, 12))
    within do
      waiting.visit_changes.sole.open!(by: @owner)
      assert_empty waiting.reminders, "#{other.uid}: texted today that it's booked for tomorrow"
    end
  end

  test "a booking texted earlier still gets its reminder the day before, and a moved one a new one" do
    visit = book(Date.new(2027, 1, 13))
    within { waiting.visit_changes.sole.open!(by: @owner) }
    travel_to Time.utc(2027, 1, 12, 15)
    within do
      waiting.reminders.sole.open!(by: @owner)
      assert_empty waiting.reminders
      visit.reload.reschedule!({ scheduled_on: Date.new(2027, 1, 20) }, by: @owner)
      waiting.visit_changes.sole.skip!(by: @owner)
    end
    travel_to Time.utc(2027, 1, 19, 15)
    within { assert_equal [ visit.id ], waiting.reminders.sole.visits.map(&:id) }
  end

  test "a late invoice is listed, comes back a week after it's texted or skipped, and goes once it's paid" do
    invoice = late_invoice
    get admin_texts_to_send_path
    assert_select "#text-invoice-#{invoice.uid}", /#{invoice.number}, \$145\.00, 6 days late/
    post admin_open_text_to_send_path("invoice-#{invoice.uid}")
    follow_redirect!
    assert_select "#ready-text", %r{Invoice #{invoice.number} for \$145\.00 was due Jan 5\. Here it is: http\S+/c/}
    within { assert_empty waiting.late_invoices }

    travel 6.days
    within { assert_empty waiting.late_invoices }
    travel 2.days
    within { assert_equal 1, waiting.late_invoices.size }
    post admin_skip_text_to_send_path("invoice-#{invoice.uid}")
    within { assert_empty waiting.late_invoices }
    travel 8.days
    within do
      invoice.reload.record_payment!(by: @owner, amount: invoice.balance, received_on: @business.today, payment_method: "cash")
      assert_empty waiting.late_invoices
    end
    get admin_invoice_path(invoice)
    assert_match "Late reminder opened as a text", response.body
  end

  test "one handled meanwhile says so, and an empty list says you're caught up" do
    post admin_open_text_to_send_path("visit-nope")
    assert_redirected_to admin_texts_to_send_path
    follow_redirect!
    assert_select ".toast", /isn't needed any more/
    assert_select "h2, h3", /All caught up/
  end

  test "Home lists them, and links aren't handed out while Shadetree checks the business's name" do
    visit = book(Date.new(2027, 1, 12), notify: false)
    late_invoice
    get admin_root_path
    assert_select "#group-texts_to_send", /Maria Lopez/
    @business.update_columns(send_review_requested_at: Time.current)
    get admin_texts_to_send_path
    assert_select "li[id^=text-invoice-]", 0
    post admin_open_text_to_send_path("visit-#{visit.uid}")
    follow_redirect!
    assert_select "#ready-text", 1
    assert_no_match %r{/c/}, css_select("#ready-text").text
  end

  test "a technician sees the texts for visits they're on, without invoices" do
    tech = User.create!(email: "marcus@example.com", password: "password123", first_name: "Marcus", last_name: "Reyes", confirmed_at: Time.current)
    BusinessUser.create!(user: tech, business: @business, role: "technician")
    mine = book(Date.new(2027, 1, 12), notify: false, assignee_ids: [ tech.id ])
    theirs = book(Date.new(2027, 1, 12), notify: false)
    invoice = late_invoice
    sign_in tech
    post switch_admin_business_path, params: { business: @business.uid }

    get admin_my_day_path
    assert_select "#texts-waiting", /1 text to send/
    get admin_texts_to_send_path
    assert_select "#text-visit-#{mine.uid}"
    assert_select "#text-visit-#{theirs.uid}", 0
    assert_no_match(/\$145/, response.body)
    [ "visit-#{theirs.uid}", "invoice-#{invoice.uid}" ].each do |id|
      post admin_open_text_to_send_path(id)
      assert_redirected_to admin_texts_to_send_path
      assert_nil flash[:phone_text]
    end
    post admin_open_text_to_send_path("visit-#{mine.uid}"), params: { job: @job.uid } # no job page for them
    assert_redirected_to admin_texts_to_send_path
    assert_match "it's Marcus from", flash[:phone_text].to_h.stringify_keys["body"]
  end

  test "an opened text goes from the list once the visit changes, and opening one again changes nothing else" do
    visit = book(Date.new(2027, 1, 12), notify: false)
    within { waiting.reminders.sole.open!(by: @owner) }
    within { visit.reload.reschedule!({ scheduled_on: Date.new(2027, 1, 20) }, by: @owner) }
    within do
      assert_empty waiting.opened_today, "the reminder is no longer true"
      waiting.visit_changes.sole.open!(by: @owner)
      assert_equal "changed", waiting.opened_today.sole.kind
      told = visit.reload.texted
      travel 1.hour
      waiting.opened_today.sole.open!(by: @owner)
      assert_equal told, visit.reload.texted
      visit.cancel!(by: @owner)
      assert_equal "cancelled", waiting.visit_changes.sole.kind
      assert_empty waiting.opened_today
    end
    travel_to Time.utc(2027, 1, 19, 15)
    within { visit.reload.restore!(by: @owner) }
    within { assert_equal [ "reminder" ], waiting.waiting.map(&:kind), "they never heard it was cancelled" }
  end

  test "a visit that's under way, done or past its time isn't news" do
    visit = book(Date.new(2027, 1, 11))
    travel 1.minute
    within { assert_empty waiting.visit_changes, "its window ended at 10" }
    visit.update_columns(starts_at: 2.hours.from_now, window_ends_at: 4.hours.from_now)
    within do
      assert_equal 1, waiting.visit_changes.size
      visit.reload.complete!(by: @owner)
      assert_empty waiting.visit_changes
    end
  end

  test "kinds turned off aren't offered, the others still are" do
    @business.update!(client_visit_emails: { "scheduled" => "0" })
    visit = book(Date.new(2027, 1, 20))
    within do
      assert_empty waiting.visit_changes
      visit.reload.reschedule!({ scheduled_on: Date.new(2027, 1, 21) }, by: @owner)
      assert_equal "changed", waiting.visit_changes.sole.kind
    end
  end

  test "news still waits when the next change is made quietly, or the client gains an email" do
    visit = book(Date.new(2027, 1, 20))
    within do
      visit.reload.reschedule!({ scheduled_on: Date.new(2027, 1, 21) }, by: @owner, notify_client: false)
      assert_match "You're booked for Thu, Jan 21", waiting.visit_changes.sole.message(by: @owner)
      @maria.contact_methods.create!(kind: "email", value: "maria@example.com")
      assert_equal 1, waiting.visit_changes.size
    end
  end

  test "a change of time zone keeps what they were texted" do
    visit = book(Date.new(2027, 1, 20))
    within { waiting.visit_changes.sole.open!(by: @owner) }
    @business.update!(timezone: "America/Chicago")
    within { assert_nil visit.reload.text_change_kind }
  end

  test "two jobs of one client are one text, and the schedule says it's waiting" do
    book(Date.new(2027, 1, 20))
    within { Job.create!(client: @maria, title: "Mowing").visits.new(scheduled_on: Date.new(2027, 1, 22), timing: "anytime").schedule!(by: @owner) }
    within { assert_match "You're booked for these visits: Wed, Jan 20, 8-10 am; Fri, Jan 22.", waiting.visit_changes.sole.message(by: @owner) }
    get admin_schedule_path
    assert_select "#texts-waiting", /1 text to send/
  end

  test "another business's texts are never found" do
    other = Tenancy.with_business(businesses(:two)) do
      client = Client.create!(display_name: "Aiko", contact_methods_attributes: [ { kind: "phone", value: "5125550122" } ])
      Job.create!(client:, title: "Moss").visits.new(scheduled_on: Date.new(2027, 1, 12), timing: "anytime").tap { _1.schedule!(by: nil) }
    end
    get admin_texts_to_send_path
    assert_no_match(/Aiko/, response.body)
    post admin_open_text_to_send_path("visit-#{other.uid}")
    assert_nil flash[:phone_text]
  end

  test "the morning email goes to the office once a day, from 8 am, only when there's something" do
    visit = book(Date.new(2027, 1, 12), notify: false)
    late_invoice
    notices = -> { within { Notification.where(kind: "texts_to_send").to_a } }
    travel_to(Time.utc(2027, 1, 11, 12, 4)) { TextsToSendNoticeJob.perform_now } # 7:04 am
    assert_empty notices.call
    travel_to(Time.utc(2027, 1, 11, 13, 4)) { assert_enqueued_emails(1) { TextsToSendNoticeJob.perform_now } }
    assert_equal [ "2 texts to send today", "1 visit reminder and 1 late invoice." ], notices.call.sole.then { [ _1.title, _1.body ] }
    travel_to(Time.utc(2027, 1, 11, 14, 4)) { TextsToSendNoticeJob.perform_now }
    assert_equal 1, notices.call.size

    within do
      visit.reload.cancel!(by: @owner, notify_client: false)
      waiting.late_invoices.sole.skip!(by: @owner)
    end
    travel_to(Time.utc(2027, 1, 12, 13, 4)) { TextsToSendNoticeJob.perform_now }
    assert_equal 1, notices.call.size
  end

  private

  def within(&) = Tenancy.with_business(@business, &)
  def waiting = TextsToSend.new(@business)
  def visit = @job.visits.order(:id).last

  def book(on, notify: true, **fields)
    within { @job.visits.new(scheduled_on: on, timing: "window", start_time: "08:00", window_end_time: "10:00", **fields).tap { _1.schedule!(by: @owner, notify_client: notify) } }
  end

  def book_by_form(on)
    post admin_job_visits_path(@job), params: { visit: { scheduled_on: on.iso8601, timing: "window", start_time: "08:00", window_end_time: "10:00", duration_minutes: 60 }, confirmed_warnings: "x" }
  end

  def late_invoice
    within do
      Invoice.start(client: @maria).tap do |invoice|
        invoice.sync_line_items([ { "key" => "a", "name" => "Cleanup", "quantity" => "1", "unit_price" => "145", "taxable" => "0" } ])
        invoice.save!
        invoice.mark_sent!(by: @owner, channel: "link")
        invoice.update_columns(issued_on: Date.new(2026, 12, 29), due_on: Date.new(2027, 1, 5))
      end
    end
  end
end
