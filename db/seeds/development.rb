# Demo data for local development. Safe to run repeatedly.
# Sign in as any of these users with the password below.

demo_password = "shadetree-demo-1"

def demo_user(email, first_name, last_name, password)
  User.find_or_initialize_by(email: email).tap do |user|
    user.first_name = first_name
    user.last_name = last_name
    if user.new_record?
      user.password = password
      user.skip_confirmation!
    end
    user.accept_legal_terms!(save: false) if user.terms_version.blank? || user.legal_documents_to_accept.any? # demo people have accepted the current Terms
    user.save!
  end
end

owner = demo_user("owner@example.com", "Dana", "Whitaker", demo_password)
admin = demo_user("admin@example.com", "Priya", "Shah", demo_password)
technician = demo_user("tech@example.com", "Marcus", "Reyes", demo_password)

business = Business.find_or_create_by!(name: "Oakline Lawn & Landscape", owner: owner) do |b|
  b.industry = "landscaping"
  b.email = "hello@oakline.example.com"
  b.phone = "(555) 380-4410"
  b.timezone = "America/New_York"
  b.currency = "USD"
  b.brand_color = "#9A3412"
  b.onboarded_at = Time.current
end
business.confirm_email! unless business.email_confirmed? # #673: as if the link had been opened

# BIL-01: the demo business is on Pro (five people, automations; "Powered by Shadetree" off). Run
# `bin/rails plans:comp` or change it in the console to see other plans. #615: Starter is
# retired, so a demo seeded on it before moves to Pro.
business.update!(plan: Plan.find_by!(key: "pro"), billing_cycle_anchor: business.billing_cycle_anchor || 40.days.ago.change(hour: 15)) if business.plan.key.in?(%w[free starter]) # BIL-02: a billing cycle
# #579: the demo crew is bigger than Pro's five people, so Shadetree "comped" room for ten
# (OPS-04's per-business limit); without it new quotes and visits would be on hold.
business.update!(plan_overrides: business.plan_overrides.merge("limits" => business.plan_overrides.fetch("limits", {}).merge("team_members" => 10)))

{ admin => "admin", technician => "technician" }.each do |user, role|
  BusinessUser.find_or_create_by!(business: business, user: user) { |m| m.role = role }
end

Tenancy.with_business(business) do
  # Hours and closures (CAT-06): weekdays 8–5 and Saturday mornings, Christmas every year,
  # and a half day on the next Christmas Eve.
  business.update!(weekly_hours: WeeklyHours::WEEKDAYS_8_TO_5.merge("6" => { "opens" => "08:00", "closes" => "12:00" })) if business.weekly_hours.nil?
  # PLT-15: default quote terms, so a quote's document on the staff page shows its Terms heading
  # (the second heading after its title was dropped there).
  business.update!(quote_terms: "Prices are valid for 30 days. We'll confirm the visit date once you approve.") if business.quote_terms.blank?
  # PAY-02 (#492): how clients can pay besides online, shown on invoices.
  business.update!(payment_instructions: "Check made out to Oakline Lawn & Landscape, or cash when we visit.") if business.payment_instructions.blank?
  Closure.find_or_create_by!(reason: "Christmas Day") { _1.assign_attributes(starts_on: Date.new(2026, 12, 25), repeats_yearly: true) }
  eve = Date.new(business.today.year, 12, 24)
  Closure.find_or_create_by!(reason: "Christmas Eve, closing at noon") { _1.assign_attributes(starts_on: eve, part_of_day: true, start_time: "12:00", end_time: "") }
  # CAT-07: a second location (the locations feature is comped for the demo), where Priya works.
  business.update!(plan_overrides: business.plan_overrides.deep_merge("features" => { "locations" => true }))
  north = Location.find_or_create_by!(name: "North yard") do |location|
    location.assign_attributes(phone: "(555) 380-4499", email: "north@example.com", address_line1: "88 Ridge Road", city: "Brookfield", region: "CT", postal_code: "06804")
  end
  north.confirm_email! unless north.email_confirmed? # #673
  LocationMember.find_or_create_by!(location: north, user: admin)
  # Tax rates (CAT-04): state and county, applied to new documents.
  TaxRate.find_or_create_by!(name: "State sales tax") { _1.percent = "6.25" }
  county = TaxRate.find_or_create_by!(name: "County") { _1.percent = "1" }
  # #586: the county rate was 0.75% before; its page shows the change.
  county.percent_changes.create!(from_percent: "0.75", to_percent: "1", changed_by: owner, created_at: 3.months.ago) if county.percent_changes.none?
  # Catalog (CAT-03, CAT-05): the landscaping starter services, with demo prices.
  preset = IndustryPreset.for("landscaping")
  preset&.add_to_catalog!(preset.item_list.map(&:name))
  { "Lawn mowing" => "45", "Leaf cleanup" => "180", "Spring cleanup" => "240", "Mulch installation" => "85",
    "Fertilizer application" => "65", "Aeration" => "120" }.each do |name, price|
    item = CatalogItem.find_by(name:)
    item.update!(unit_price: price) if item && item.unit_price.nil?
  end
  # #483: two more services on "Price on quote", so Set your prices shows a few rows.
  { "Gutter cleaning" => [ "Seasonal", "visit" ], "Tree and stump removal" => [ "Landscaping", "each" ] }.each do |name, (category, unit)|
    CatalogItem.find_or_create_by!(name:) { _1.assign_attributes(unit:, category: CatalogCategory.find_by(name: category)) }
  end
  # CAT-08: North yard charges more for mowing and applies only the state tax by default.
  mowing = CatalogItem.find_by(name: "Lawn mowing")
  LocationPrice.find_or_create_by!(location: north, catalog_item: mowing) { _1.unit_price = "55" } if mowing
  north.update!(tax_rate_ids: TaxRate.where(name: "State sales tax").pluck(:id)) if north.tax_rate_ids.nil?
  # #642 (D2): a service billed as used: a quote shows it at its price each, and a job bills what it uses.
  CatalogItem.find_or_create_by!(name: "Weed control, as needed") { _1.assign_attributes(unit: "each", unit_price: "12", billed_as_used: true) }
  # PLT-19: a retired service, so the services list shows its Archived tab.
  CatalogItem.find_or_create_by!(name: "Snow plowing") { _1.assign_attributes(unit: "visit", unit_price: "95") }.then { _1.archive! unless _1.archived? }

  # Clients (CLI-01, CLI-02).
  [
    [ "Maria Lopez", "Lopez Rentals", "(555) 380-1200", "maria@lopez.example.com", "12 Elm St", %w[commercial weekly] ],
    [ "Sam Okafor", nil, "555-380-2299", nil, "9 Oak Ave", %w[weekly] ],
    [ "Grace Chen", nil, "555.380.3141", "grace.chen@example.com", "77 Birch Rd", [] ],
    [ "Riverside HOA", "Riverside Homeowners Assoc.", "555-380-4000", "board@riverside.example.com", "1 Riverside Dr", %w[commercial] ],
    [ "Tom Becker", nil, "555-380-5512", nil, "403 Maple Ct", [] ]
  ].each do |name, company, phone, email, street, tags|
    next if Client.exists?(display_name: name)

    contacts = [ { kind: "phone", value: phone, label: "Mobile" } ]
    contacts << { kind: "email", value: email } if email
    Client.create!(display_name: name, company_name: company, tags:, contact_methods_attributes: contacts,
                   properties_attributes: [ { address_line1: street, city: "Asheville", region: "NC", postal_code: "28801", billing: true } ])
  end
end

Tenancy.with_business(business) do
  # A draft quote (QTE-01) for the first demo client, from catalog items.
  maria = Client.find_by(display_name: "Maria Lopez")
  if maria && !Quote.exists?(client: maria)
    quote = Quote.start(client: maria, created_by: owner)
    rows = CatalogItem.where(name: [ "Spring cleanup", "Mulch installation" ]).map.with_index do |item, i|
      { "key" => "seed-#{i}", "catalog_item" => item.uid, "name" => item.name, "description" => item.description,
        "quantity" => i.zero? ? "1" : "4", "unit" => item.unit_label, "unit_price" => item.unit_price&.to_s || "0", "taxable" => "1" }
    end
    quote.title = "Spring cleanup"
    quote.message = "Thanks for walking the yard with me. Here's what we talked about."
    quote.sync_line_items(rows)
    quote.save!
  end

  # A sent quote (QTE-04: sent as a link, so the seed sends no email), to see the client page.
  sent_to = Client.where.not(id: maria&.id).order(:id).first
  if sent_to && !Quote.exists?(client: sent_to)
    quote = Quote.start(client: sent_to, created_by: owner)
    item = CatalogItem.find_by(name: "Spring cleanup")
    quote.title = "Weekly mowing, spring"
    quote.sync_line_items([ { "key" => "seed-0", "catalog_item" => item&.uid, "name" => item&.name || "Spring cleanup",
                              "quantity" => "1", "unit_price" => item&.unit_price&.to_s || "150", "taxable" => "1" } ])
    quote.save!
    quote.mark_sent!(by: owner, channel: "link")
    link = quote.client_link!
    puts "Client page for quote #{quote.number}: http://localhost:3000/c/#{link.token}"
  end
  # QA #274: that quote then emailed, and the mail server refused it (recorded as the delivery
  # job would; nothing is sent), so it shows the "Email not delivered" warning and Resend.
  undelivered = sent_to && Quote.find_by(client: sent_to, status: "sent")
  if undelivered && undelivered.sends.none? { _1.channel == "email" }
    email = EmailMessage.create!(kind: "quote_sent", to: sent_to.primary_email&.value || "client@example.com", related: undelivered)
    undelivered.mark_sent!(by: owner, channel: "email", recipient: email.to, email_message: email)
    email.mark!("failed", error: "The mail server refused the email (554 5.7.1).", announce: true)
  end

  # QTE-05: one quote the client approved through their link, one they asked to change. (The
  # team notices and the approval confirmation go to letter_opener when the queue runs.)
  [ [ "Hedge trimming", :approve, { signer_name: nil, terms_accepted: "1", ip_address: "127.0.0.1", device: "iPhone, Safari" } ],
    [ "Fall cleanup", :request_changes, { message: "Could you leave out the side yard? We'll do that one ourselves." } ] ].each_with_index do |(title, action, attributes), index|
    client = Client.order(:id).offset(2 + index).first
    next if client.nil? || Quote.exists?(client:)

    quote = Quote.start(client:, created_by: owner)
    quote.title = title
    quote.sync_line_items([ { "key" => "seed-0", "name" => title, "quantity" => "1", "unit_price" => "240", "taxable" => "1" } ])
    if action == :request_changes # PLT-20: a photo, so the staff quote's document card shows its files
      photo = (Vips::Image.xyz(800, 600)[1] / 6 + [ 110, 140, 90 ]).cast(:uchar).jpegsave_buffer
      quote.attachments.attach(io: StringIO.new(photo), filename: "side-yard.jpg", content_type: "image/jpeg")
    end
    quote.save!
    quote.mark_sent!(by: owner, channel: "link")
    link = quote.client_link!
    attributes = attributes.merge(signer_name: client.display_name) if action == :approve
    # Hedge trimming gets no job: it's billed straight from the quote below (PAY-06).
    auto = business.auto_create_jobs
    business.update_columns(auto_create_jobs: false) if title == "Hedge trimming"
    quote.record_response!(action, link:, version: quote.lock_version, **attributes)
    business.update_columns(auto_create_jobs: auto)
  end

  # QTE-06: the changes request answered with a revision, sent again.
  changed = Quote.find_by(title: "Fall cleanup", status: "changes_requested", revision: 1)
  if changed
    changed.revise!(by: owner)
    changed.sync_line_items([ { "key" => "seed-0", "name" => "Fall cleanup", "description" => "Front and back; side yard left out",
                                "quantity" => "1", "unit_price" => "200", "taxable" => "1" } ])
    changed.save!
    changed.mark_sent!(by: owner, channel: "link")
  end

  # JOB-01: the approved quote above became a job on its own; add one agreed by phone, with
  # crew instructions, and one already done.
  first_client = Client.order(:id).first
  if first_client && !Job.exists?(quote_id: nil)
    gutters = Job.new(client: first_client, property: first_client.primary_property, created_by: owner, title: "Gutter cleaning",
                      instructions: "Ladder goes on the left side of the house. Bag the debris and leave it by the curb.")
    gutters.line_items.build(name: "Gutter cleaning", description: "Front and back, with downspouts flushed", quantity: 1, unit: "visit", unit_price: "165")
    gutters.save!
    Job.create!(client: first_client, property: first_client.primary_property, created_by: owner, title: "Spring aeration").complete!(by: owner)
  end

  # JOB-03: a full week on the calendar: weekly mowing for a few clients, spread over the crew,
  # with an overlap, an "anytime" visit and one nobody's on yet.
  unless Job.exists?(title: "Weekly mowing")
    crew = User.where(email: %w[owner@example.com admin@example.com tech@example.com]).index_by(&:email)
    week = business.today.beginning_of_week
    plan = [ [ 0, "exact", "08:00", 90, %w[tech@example.com] ], [ 0, "exact", "10:30", 60, %w[tech@example.com] ],
             [ 1, "window", "09:00", 120, %w[admin@example.com] ], [ 1, "exact", "09:30", 60, %w[tech@example.com] ],
             [ 2, "anytime", nil, 60, %w[owner@example.com] ], [ 2, "exact", "13:00", 120, %w[tech@example.com admin@example.com] ],
             [ 3, "exact", "08:30", 60, [] ], [ 4, "window", "12:00", 90, %w[admin@example.com] ], [ 4, "exact", "15:00", 60, %w[tech@example.com] ] ]
    clients = Client.order(:id).to_a
    plan.each_with_index do |(day, timing, at, minutes, people), index|
      client = clients[index % clients.size] # fewer clients than visits: some get two
      job = Job.create!(client:, property: client.primary_property, created_by: owner, title: "Weekly mowing")
      job.visits.new(scheduled_on: week + day, timing:, start_time: at, window_end_time: (timing == "window" ? (Time.zone.parse(at) + 2.hours).strftime("%H:%M") : nil),
                     duration_minutes: minutes, assignee_ids: people.filter_map { crew[_1]&.id }, created_by: owner).schedule!(by: owner, notify_client: false)
    end
  end
end

# PAY-01/PAY-02: the approved quote billed and sent by link (half paid, PAY-05), and a draft
# for the gutter job.
Tenancy.with_business(business) do
  owner = User.find_by!(email: "owner@example.com")
  approved = Quote.where(status: "approved").order(:id).first # Hedge trimming, not PLT-14's Tree removal
  if approved && approved.invoices.none?
    invoice = Invoice.from_quote!(approved, by: owner)
    invoice.mark_sent!(by: owner, channel: "link")
    invoice.client_link!
  end
  # PAY-05: part of it paid by check.
  if invoice && invoice.payments.none?
    invoice.record_payment!(by: owner, amount: Money.new(invoice.total_cents / 2, invoice.currency), received_on: business.today, payment_method: "check",
                            reference: "1042", note: "Half now, the rest when the job's done.")
  end
  gutters = Job.find_by(title: "Gutter cleaning")
  if gutters&.open? # done, and a draft invoice for it
    gutters.complete!(by: owner)
    Invoice.from_job!(gutters, by: owner)
  end
end

# PLT-14: an approved quote whose job isn't billed yet.
Tenancy.with_business(business) do
  owner = User.find_by!(email: "owner@example.com")
  client = Client.order(:id).second
  if client && !Quote.exists?(title: "Tree removal")
    quote = Quote.start(client:, created_by: owner)
    quote.title = "Tree removal"
    quote.sync_line_items([ { "key" => "seed-0", "name" => "Tree removal", "quantity" => "1", "unit_price" => "480", "taxable" => "1" } ])
    quote.save!
    quote.mark_sent!(by: owner, channel: "link")
    quote.record_response!(:approve, link: quote.client_link!, version: quote.lock_version, signer_name: client.display_name,
                           terms_accepted: "1", ip_address: "127.0.0.1", device: "Computer, Chrome") # the job follows (JOB-01)
  end
end

Tenancy.with_business(business) do
  owner = User.find_by!(email: "owner@example.com")
  # JOB-02: the job from the approved Tree removal quote booked over two days with the technician, one in
  # an arrival window and one at a start time.
  from_quote = Job.find_by(title: "Tree removal")
  if from_quote && from_quote.visits.none?
    tech = User.find_by(email: "tech@example.com")
    monday = business.today.next_occurring(:monday)
    from_quote.visits.new(scheduled_on: monday, timing: "window", start_time: "08:00", window_end_time: "10:00", duration_minutes: 180,
                          assignee_ids: [ tech&.id ].compact, instructions: "Start with the tree by the fence.", created_by: owner,
                          client_note: "Please leave the side gate unlocked.").schedule!(by: owner, notify_client: false) # JOB-05
    from_quote.visits.new(scheduled_on: monday + 1, timing: "exact", start_time: "13:00", duration_minutes: 120,
                          assignee_ids: [ tech&.id, owner.id ].compact, created_by: owner).schedule!(by: owner, notify_client: false)
    from_quote.visits.first.notes.create!(user: tech, body: "Side gate was locked; the client let us in at 9.") if tech # JOB-04
  end
end

# JOB-09: a quote's work split among jobs: 6 of 10 trees this week, with the technician's and the
# owner's logged work and a stump ground on site that still needs a price; the rest of the trees
# and the gutters still to do.
Tenancy.with_business(business) do
  owner = User.find_by!(email: "owner@example.com")
  tech = User.find_by(email: "tech@example.com")
  client = Client.order(:id).third || Client.order(:id).first
  if client && !Quote.exists?(title: "Backyard trees and gutters")
    quote = Quote.start(client:, created_by: owner)
    quote.title = "Backyard trees and gutters"
    quote.set_discount("amount", "50")
    quote.sync_line_items([ { "key" => "seed-0", "name" => "Tree removal", "quantity" => "10", "unit_price" => "120", "taxable" => "1" },
                            { "key" => "seed-1", "name" => "Gutter cleaning", "quantity" => "1", "unit_price" => "165", "taxable" => "1" } ])
    quote.save!
    quote.mark_sent!(by: owner, channel: "link")
    auto = business.auto_create_jobs
    business.update_columns(auto_create_jobs: false) # this one is made by hand, from part of the quote
    quote.record_response!(:approve, by: owner, signer_name: client.display_name, message: "Agreed on site")
    business.update_columns(auto_create_jobs: auto)
    trees = quote.line_items.find_by!(key: "seed-0")
    job = Job.from_quote!(quote.reload, by: owner, picks: { trees.id => "6" })
    visit = job.visits.new(scheduled_on: business.today, timing: "exact", start_time: "09:00", duration_minutes: 240,
                           assignee_ids: [ tech&.id, owner.id ].compact, created_by: owner).tap { _1.schedule!(by: owner, notify_client: false) }
    line = job.line_items.first
    job.log_work!(user: tech, by: tech, visit:, totals: { line.id => 4 }) if tech
    job.log_work!(user: owner, by: owner, visit:, totals: { line.id => 1 })
    job.add_site_line!(user: tech || owner, by: tech || owner, visit:, name: "Stump grinding", quantity: 1)
  end
end

# PAY-06: billing completed work: two jobs from one quote, both completed.
# The hedges' job is billed on its own sent invoice; the fence's is ready to invoice, so the quote's
# Create invoice is its Primary; 3 hedges are still to do.
Tenancy.with_business(business) do
  owner = User.find_by!(email: "owner@example.com")
  client = Client.order(:id).fourth || Client.order(:id).first
  if client && !Quote.exists?(title: "Front hedges and fence")
    quote = Quote.start(client:, created_by: owner)
    quote.title = "Front hedges and fence"
    quote.sync_line_items([ { "key" => "seed-0", "name" => "Hedge trimming", "quantity" => "8", "unit_price" => "45", "taxable" => "1" },
                            { "key" => "seed-1", "name" => "Fence repair", "quantity" => "1", "unit_price" => "300", "taxable" => "1" } ])
    quote.save!
    quote.mark_sent!(by: owner, channel: "link")
    auto = business.auto_create_jobs
    business.update_columns(auto_create_jobs: false)
    quote.record_response!(:approve, by: owner, signer_name: client.display_name, message: "Agreed by phone")
    business.update_columns(auto_create_jobs: auto)
    hedges, fence = quote.line_items.to_a
    jobs = [ { hedges.id => "5" }, { fence.id => "1" } ].map { Job.from_quote!(quote.reload, by: owner, picks: _1).tap { |job| job.complete!(by: owner) } }
    # Sent as a link, so it has one, as sending makes (Copy client link shows on it).
    Invoice.from_job!(jobs.first, by: owner).tap { _1.mark_sent!(by: owner, channel: "link") }.client_link!
  end
end

# CLI-03: the request form, on, with a request from someone new.
business.update!(request_form_enabled: true)
Tenancy.with_business(business) do
  unless ServiceRequest.exists?
    services = CatalogItem.active.where(show_on_request_form: true).ordered.limit(2).map(&:uid)
    RequestSubmission.new(business:, name: "Hannah Brooks", email: "hannah@example.com", address_line1: "12 Maple St",
                          city: "Asheville", region: "NC", postal_code: "28801", timing: "As soon as possible",
                          description: "Front and back yard. The back gets a lot of shade.", service_ids: services).save
  end
  # CLI-04: one logged by phone, already in progress.
  unless ServiceRequest.exists?(source: "phone")
    client = Client.order(:id).offset(1).first
    logged = ServiceRequest.create!(client:, property: client&.properties&.first, source: "phone", created_by: owner, status: "in_progress", location: Location.find_by(name: "North yard"),
                                    description: "Called about monthly grounds maintenance next season. Wants a quote by Dec 15.")
    logged.notes.create!(business:, user: owner, body: "Site visit booked for Thursday.")
  end
  # CLI-07: follow-ups, made directly so nobody is notified or emailed: the phoned-in request
  # is a site visit for Priya on Thursday afternoon; the form's request is a call for the owner
  # that was due yesterday (overdue in the inbox).
  unless RequestFollowUp.exists?
    priya = User.find_by(email: "admin@example.com")
    thursday = business.today + ((4 - business.today.wday) % 7)
    [ [ ServiceRequest.find_by(source: "phone"), priya, { kind: "visit", scheduled_on: thursday, timing: "window", start_time: "13:00", window_end_time: "15:00",
                                                          instructions: "Walk the grounds with the facilities manager. Note the beds and the slope." } ],
      [ ServiceRequest.find_by(source: "form"), owner, { kind: "call", scheduled_on: business.today - 1, timing: "anytime", instructions: "Ask how big the back yard is." } ] ].each do |request, user, details|
      next unless request&.open? && user

      follow_up = request.create_follow_up!(business:, user:, assigned_by: owner, **details)
      ServiceRequestEvent.record!(request, :assigned, by: owner, to: follow_up.state)
      request.update!(status: "in_progress")
    end
  end
  # JOB-06, made directly so nobody is notified or emailed. Marcus (tech@example.com) has a
  # site visit for a request at 9:30 on the Monday of the demo week, between his 8:00 and 10:30
  # visits on My day, with a photo the client sent. A second, on the Friday before, is done:
  # his site photo and note are on it, ready to quote. Priya called about it first and passed it
  # back to Dana, so its history has a pass back.
  tech = User.find_by(email: "tech@example.com")
  priya = User.find_by(email: "admin@example.com")
  demo_photo = lambda do |name, rgb| # a plain gradient stands in for a photo
    { io: StringIO.new((Vips::Image.xyz(800, 600)[1] / 6 + rgb).cast(:uchar).jpegsave_buffer), filename: "#{name}.jpg", content_type: "image/jpeg" }
  end
  monday = Visit.where(job: Job.where(title: "Weekly mowing")).minimum(:scheduled_on) || business.today.beginning_of_week
  if tech && !ServiceRequest.exists?(description: "Gutters overflow at the back corner. Wants guards fitted.")
    client = Client.order(:id).offset(2).first || Client.order(:id).first
    gutters = ServiceRequest.create!(client:, property: client.properties.first, source: "phone", created_by: owner, status: "in_progress",
                                     description: "Gutters overflow at the back corner. Wants guards fitted.")
    gutters.photos.attach(demo_photo.("back-corner", [ 150, 150, 160 ]))
    follow_up = gutters.create_follow_up!(business:, user: tech, assigned_by: owner, kind: "visit", scheduled_on: monday, timing: "exact",
                                          start_time: "09:30", duration_minutes: 45, instructions: "Measure the run and check the fascia boards.")
    ServiceRequestEvent.record!(gutters, :assigned, by: owner, to: follow_up.state)
  end
  if tech && priya && !ServiceRequest.exists?(description: "Patio pavers sinking by the back steps.")
    client = Client.order(:id).offset(3).first || Client.order(:id).first
    patio = ServiceRequest.create!(client:, property: client.properties.first, source: "phone", created_by: owner, status: "in_progress",
                                   description: "Patio pavers sinking by the back steps.")
    friday = monday - 3
    follow_up = patio.create_follow_up!(business:, user: tech, assigned_by: owner, kind: "visit", scheduled_on: friday, timing: "exact", start_time: "14:00",
                                        instructions: "See how much of the patio needs relaying.", done_by: tech,
                                        done_at: business.time_zone.local(friday.year, friday.month, friday.day, 14, 50))
    passed_back = "Wants it fixed before spring. Someone should go and look at it."
    patio.notes.create!(business:, user: priya, body: passed_back)
    patio.notes.create!(business:, user: tech, body: "About 12 sq ft has sunk; the base washed out under the downspout. Relay it and add a drain.")
    patio.site_photos.attach(demo_photo.("patio", [ 120, 110, 90 ]).merge(metadata: { "uploaded_by" => tech.id }))
    call = { "user_id" => priya.id, "kind" => "call", "duration_minutes" => 15 }
    ServiceRequestEvent.record!(patio, :assigned, by: owner, to: follow_up.snapshot.merge(call))
    ServiceRequestEvent.record!(patio, :done, by: priya, from: follow_up.snapshot.merge(call))
    ServiceRequestEvent.record!(patio, :passed_back, by: priya, from_user_id: priya.id, to_user_id: owner.id)
    ServiceRequestEvent.record!(patio, :reassigned, by: owner, from_user_id: owner.id, to_user_id: tech.id)
    ServiceRequestEvent.record!(patio, :done, by: tech, from: follow_up.state)
  end
  # JOB-07: one open request nobody has yet, to book from a slot on the calendar.
  unless ServiceRequest.exists?(description: "Asked about taking down a dead maple by the drive.")
    client = Client.order(:id).offset(3).first || Client.order(:id).first
    ServiceRequest.create!(client:, property: client.properties.first, source: "phone", created_by: owner, description: "Asked about taking down a dead maple by the drive.",
                           timing: "As soon as possible") # #497: the badge in the help picture
  end
  # JOB-06 (owner, 2026-11-22): Priya's only work today is a call for a request, so Home shows
  # it under "Your visits today" instead of "Nothing booked". Made directly; nobody is emailed.
  if priya && !ServiceRequest.exists?(description: "Wants the hedges along the street cut back.")
    client = Client.order(:id).offset(1).first || Client.order(:id).first
    hedges = ServiceRequest.create!(client:, property: client.properties.first, source: "phone", created_by: owner, status: "in_progress",
                                    description: "Wants the hedges along the street cut back.")
    follow_up = hedges.create_follow_up!(business:, user: priya, assigned_by: owner, kind: "call", scheduled_on: business.today, timing: "exact",
                                         start_time: "11:00", instructions: "Ask how tall they want them left.")
    ServiceRequestEvent.record!(hedges, :assigned, by: owner, to: follow_up.state)
  end
  # NTF-03: one customized client email (Settings → Messages; editing needs a plan with templates).
  MessageTemplate.create_with(subject: "See you tomorrow, {{client_first_name}}",
                              body: "Hi {{client_first_name}},\n\nJust a reminder that we'll be there tomorrow, {{visit_window}}. " \
                                    "Please leave the side gate unlocked.\n\nThanks!").find_or_create_by!(kind: "visit_reminder")
  # NTF-04: the quote follow-up recipe (Settings → Automations; runs need a plan with automations).
  AutomationRecipe.install!("quote_follow_up", by: owner) unless AutomationRule.exists?(recipe: "quote_follow_up")
  # ACC-07: a role of the business's own (Team → Roles; giving it needs a plan with custom roles).
  dispatcher_role = Role.create_with(permissions: %w[schedule field_work]).find_or_create_by!(name: "Dispatcher")
  # JOB-08: Dee (dispatch@example.com) is a Dispatcher: the schedule and My day, not requests, so
  # the demo week's request follow-ups are "Busy" on her calendar.
  dee = demo_user("dispatch@example.com", "Dee", "Morgan", demo_password)
  BusinessUser.find_or_create_by!(business:, user: dee) { _1.assign_attributes(role: "custom", role_id: dispatcher_role.id) }
  # QTE-07 (owner, 2026-11-22): built-in Technicians quote the requests given to them and the
  # office sends what they draft: Marcus (tech@example.com) has a draft, from a site visit he did,
  # marked ready for review. Riley (senior@example.com) is a "Senior tech", a custom role that
  # also sends their own quotes: a done site visit is waiting for Riley to quote and send.
  # Made directly, so nobody is notified or emailed.
  senior_role = Role.find_or_create_by!(name: "Senior tech") { _1.permissions = %w[field_work quote_requests send_own_quotes] }
  senior_role.update!(permissions: %w[field_work quote_requests send_own_quotes]) unless senior_role.permissions.include?("send_own_quotes")
  riley = demo_user("senior@example.com", "Riley", "Park", demo_password)
  BusinessUser.find_or_create_by!(business:, user: riley) { _1.assign_attributes(role: "custom", role_id: senior_role.id) }
  if tech && !Quote.exists?(created_by: tech)
    client = Client.order(:id).first
    mulch = CatalogItem.active.find_by(name: "Mulch installation") || CatalogItem.active.first
    request = ServiceRequest.create!(client:, property: client.properties.first, source: "phone", created_by: owner, status: "in_progress",
                                     description: "Wants the beds edged and mulched before spring.",
                                     services: mulch ? [ { "catalog_item_id" => mulch.id, "name" => mulch.name } ] : [])
    follow_up = request.create_follow_up!(business:, user: tech, assigned_by: owner, kind: "visit", scheduled_on: business.today - 1,
                                          timing: "exact", start_time: "10:00", done_at: 1.day.ago, done_by: tech)
    ServiceRequestEvent.record!(request, :assigned, by: owner, to: follow_up.state)
    quote = request.create_quote!(by: tech)
    quote.update!(title: "Bed edging and mulch", ready_for_review_at: 2.hours.ago, ready_for_review_by: tech)
    QuoteEvent.record!(quote, :ready_for_review, by: tech)
  end
  unless ServiceRequest.exists?(description: "Wants the back lawn aerated and overseeded.")
    client = Client.order(:id).offset(1).first || Client.order(:id).first
    aeration = CatalogItem.active.find_by(name: "Aeration") || CatalogItem.active.first
    lawn = ServiceRequest.create!(client:, property: client.properties.first, source: "phone", created_by: owner, status: "in_progress",
                                  description: "Wants the back lawn aerated and overseeded.",
                                  services: aeration ? [ { "catalog_item_id" => aeration.id, "name" => aeration.name } ] : [])
    follow_up = lawn.create_follow_up!(business:, user: riley, assigned_by: owner, kind: "visit", scheduled_on: business.today - 1,
                                       timing: "exact", start_time: "15:00", done_at: 1.day.ago, done_by: riley)
    ServiceRequestEvent.record!(lawn, :assigned, by: owner, to: follow_up.state)
  end
  # QTE-08: Lawn mowing and Leaf cleanup are services technicians send without review, up to
  # $500 a quote. Marcus has a done site visit for mowing: his quote for it can go straight out.
  CatalogItem.active.where(name: [ "Lawn mowing", "Leaf cleanup" ]).update_all(send_without_review: true)
  business.update!(without_review_cap: "500") if business.without_review_cap.nil?
  mowing = CatalogItem.active.find_by(name: "Lawn mowing")
  if tech && mowing && !ServiceRequest.exists?(description: "Weekly mowing from April, front and back.")
    client = Client.order(:id).offset(2).first || Client.order(:id).first
    mow = ServiceRequest.create!(client:, property: client.properties.first, source: "phone", created_by: owner, status: "in_progress",
                                 description: "Weekly mowing from April, front and back.", services: [ { "catalog_item_id" => mowing.id, "name" => mowing.name } ])
    follow_up = mow.create_follow_up!(business:, user: tech, assigned_by: owner, kind: "visit", scheduled_on: business.today - 1,
                                      timing: "exact", start_time: "13:00", done_at: 1.day.ago, done_by: tech)
    ServiceRequestEvent.record!(mow, :assigned, by: owner, to: follow_up.state)
  end
  puts "Request form: http://localhost:3000/request/#{business.handle}"
end

# MKT-02: a couple of contact-form messages, one flagged as spam (operators see them at /ops/messages).
unless ContactMessage.exists?
  ContactMessage.create!(name: "Dana Whitfield", email: "dana@example.com", business_name: "Whitfield Cleaning", industry: "cleaning",
                         body: "We're a crew of four. Can each cleaner see only their own visits?", notified_at: Time.current)
  ContactMessage.create!(name: "SEO Pro", email: "seo@example.com", body: "Cheap backlinks for your site", spam_reason: "spam words")
end
# MKT-02 part 2: one already answered, for the console's Handled tab.
unless ContactMessage.handled.exists?
  ContactMessage.create!(name: "Luis Ortega", email: "luis@example.com", business_name: "Ortega Pool Care", industry: "other",
                         body: "Do you support recurring weekly visits?", notified_at: 3.days.ago, created_at: 3.days.ago, handled_at: 2.days.ago)
end

puts "Demo data ready. Sign in as owner@example.com, admin@example.com, tech@example.com, senior@example.com or dispatch@example.com " \
     "with password #{demo_password}."

# ACC-06: a second signed-in browser for the demo owner, so the account page's list has two.
owner = User.find_by!(email: "owner@example.com")
unless owner.user_sessions.active.where("user_agent LIKE ?", "%iPhone%").exists?
  owner.user_sessions.create!(secret_digest: UserSession.digest(SecureRandom.base58(32)), last_active_at: 3.hours.ago, ip_address: "203.0.113.24",
                              user_agent: "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1")
end

# ACC-06: a former member who deleted their account, so the team page and past work show it.
unless User.where.not(deleted_at: nil).exists?
  former = User.create!(email: "former@example.com", password: demo_password, first_name: "Jordan", last_name: "Lee", confirmed_at: 1.year.ago)
  BusinessUser.create!(user: former, business:, role: "technician")
  former.delete_account!
end

# ACC-09: team profiles. Marcus has a photo, title and work phone (Priya set his title, so his
# Team row has a history); Priya and Dana have photos and titles; Dee has none (initials). Clients
# see none of it until "Show team profiles to clients" is on (Settings → Messages).
demo_face = lambda do |rgb| # a plain face-like disc stands in for a photo
  image = (Vips::Image.black(400, 400) + rgb).cast(:uchar).copy(interpretation: :srgb)
  { io: StringIO.new(image.draw_circle([ 224, 186, 160 ], 200, 170, 110, fill: true).jpegsave_buffer), filename: "face.jpg", content_type: "image/jpeg" }
end
{ "tech@example.com" => [ "Lead technician", "(555) 380-4415", [ 52, 120, 84 ] ], "admin@example.com" => [ "Office manager", nil, [ 120, 84, 150 ] ],
  "owner@example.com" => [ "Owner", nil, [ 160, 96, 60 ] ] }.each do |email, (title, phone, rgb)|
  member = business.business_users.find_by(user: User.find_by(email:)) or next
  next if member.photo.attached?

  member.update!(photo: demo_face.(rgb), title:, work_phone: phone, bio: ("Eight years on mowers and hedges. Ask me about drainage." if phone))
end
marcus = business.business_users.find_by(user: User.find_by(email: "tech@example.com"))
ProfileEvent.record!(marcus, %w[title], by: User.find_by(email: "admin@example.com")) if marcus && Tenancy.with_business(business) { ProfileEvent.none? }

# JOB-12: "On my way" is on for the demo business (off for real ones until they choose), and
# Marcus is on the way to one of today's visits: set directly, so nobody is emailed. His name and
# photo show on the client's card once "Show team profiles to clients" is on.
Tenancy.with_business(business) do
  business.update!(client_visit_emails: { "on_my_way" => "1" }) unless business.client_visit_emails.key?("on_my_way")
  tech = User.find_by(email: "tech@example.com")
  # A client without an email address, so the history's "not emailed" is true. Each seed run puts
  # the card back on, today and 30 minutes from now.
  client = Client.where.not(id: ClientContactMethod.where(kind: "email").select(:client_id)).where(erased_at: nil).order(:id).first
  job = Job.find_by(title: "Hedge touch-up") || (Job.create!(client:, property: client.primary_property, created_by: owner, title: "Hedge touch-up") if tech && client)
  if job
    visit = job.visits.first || job.visits.new(scheduled_on: business.today, timing: "anytime", duration_minutes: 60, assignee_ids: [ tech.id ], created_by: owner)
                                    .tap { _1.schedule!(by: owner, notify_client: false) }
    arrives_at = OnTheWay.round_to_five(30.minutes.from_now.in_time_zone(business.time_zone))
    visit.update_columns(scheduled_on: business.today, status: "scheduled", started_at: nil, completed_at: nil, cancelled_at: nil,
                         on_the_way_arrives_at: arrives_at, on_the_way_by_id: visit.assignments.first&.user_id)
    unless visit.events.exists?(kind: "on_the_way")
      VisitEvent.record!(visit, :on_the_way, by: visit.on_the_way_by, arrives_at: arrives_at.utc.iso8601, emailed: false, why_not: "no_email")
      ClientEvent.record!(job.client, :visit_on_the_way, subject: visit, by: visit.on_the_way_by, arrives_at: arrives_at.utc.iso8601)
    end
  end
end

# CLI-06: a finished client import with a couple of rows that didn't go in, to see the summary.
Tenancy.with_business(business) do
  unless ClientImport.exists?
    ClientImport.create!(created_by: owner, filename: "old-crm-export.csv", status: "finished", headers: [ "Name", "Email", "Phone" ],
                         mapping: { "0" => "display_name", "1" => "email", "2" => "phone" }, total_rows: 42, processed_rows: 42,
                         created_count: 39, skipped_count: 2, failed_count: 1, started_at: 1.hour.ago, finished_at: 58.minutes.ago,
                         problems: [ { "row" => 7, "reason" => "Skipped: matches Maria Lopez, a client you already have", "values" => [ "Maria L", "maria@example.com", "" ] },
                                     { "row" => 19, "reason" => "Skipped: matches Ben Carter, a client you already have", "values" => [ "Ben Carter", "", "(828) 555-0142" ] },
                                     { "row" => 31, "reason" => "“jo@@example” isn't an email address", "values" => [ "Jo Park", "jo@@example", "" ] } ])
  end
end

# OPS-01: the demo owner is an operator too (open /ops and set up two-factor).
Operator.grant!(owner) unless Operator.for(owner)

# OPS-02: an internal note on the demo business, seen in the console's business page.
business.operator_notes.create!(author: owner, body: "Beta customer since spring. Asked about a second location.", created_at: 2.weeks.ago, updated_at: 2.weeks.ago) unless business.operator_notes.exists?

# OPS-03: a past read-only support visit, listed for Owners on the Team page.
unless AuditEntry.exists?(action: "impersonation.started", business:)
  admin_member = business.business_users.joins(:user).find_by(users: { email: "admin@example.com" })&.user
  if admin_member
    { "impersonation.started" => { mode: "read_only" }, "impersonation.ended" => { minutes: 6, ended: "stopped" } }.each_with_index do |(action, data), index|
      AuditEntry.create!(operator_user: owner, operator_email: owner.email, action:, business:, target_user: admin_member,
                         reason: ("Ticket: PDF logo looks blurry" if index.zero?), data: data.merge(session: "seeded0visit"), created_at: (3.days.ago + (index * 6).minutes))
    end
  end
end

# OPS-05: a support ticket with a reply, an operator's internal note and the owner's answer by email.
Tenancy.with_business(business) do
  unless SupportTicket.exists?
    ticket = SupportTicket.open!(opened_by: owner, subject: "How do I take tax off one invoice?", category: "question", page: "/admin/invoices",
                                 browser: "Mozilla/5.0 (Macintosh) Safari/605.1.15", body: "Westgate is tax exempt for this building only. How do I take tax off just this invoice?")
    ticket.note!(owner, "Exempt building; check they have the certificate on file.")
    ticket.reply_from_operator!(owner, "Open the invoice, choose Tax on the line, then pick None. Only that invoice changes.")
    ticket.reply_from_member!(owner, "Found it, thanks. Can I make that the default for Westgate?", source: "email")
  end
end

# BIL-04: the demo business's Pro plan as a mirrored Stripe subscription, with its billing
# history (Settings → Plan, and the operator's business page). The ids are made up: they aren't
# in any Stripe account, so with test keys try Checkout from a new business instead.
Tenancy.with_business(business) do
  Subscription.where(plan: Plan.where(key: "starter")).update_all(plan_id: business.plan_id) # #615: Starter retired
  unless Subscription.exists?
    anchor = business.billing_cycle_anchor || 40.days.ago.change(hour: 15)
    business.update_columns(stripe_customer_id: "cus_demo_oakline") if business.stripe_customer_id.nil?
    starts = anchor.advance(months: ((Time.current.year * 12 + Time.current.month) - (anchor.year * 12 + anchor.month)))
    starts = starts.advance(months: -1) if starts > Time.current
    Subscription.create!(stripe_subscription_id: "sub_demo_oakline", status: "active", plan: Plan.find_by!(key: "pro"), interval: "monthly",
                         current_period_start: starts, current_period_end: starts.advance(months: 1), billing_cycle_anchor: anchor)
    BillingEvent.record!("subscribed", details: { "plan" => "Pro", "interval" => "monthly" }, at: anchor)
    BillingEvent.record!("plan_changed", details: { "from" => "Free", "to" => "Pro" }, at: anchor)
    [ anchor, anchor.advance(months: 1) ].select { _1 <= Time.current }.each_with_index do |paid_at, index|
      BillingEvent.record!("payment_succeeded", details: { "amount_cents" => 4900, "currency" => "usd", "invoice" => "DEMO-000#{index + 1}" },
                                                dedupe_key: "paid:demo#{index}", at: paid_at + 1.minute)
    end
  end
end
business.with_lock { Billing::PlanResolver.apply!(business) } # BIL-05: billing status from the above
# PAY-03: a connected Stripe account (a made-up id; nothing calls Stripe until it's used), active,
# so Settings → Payments shows its status and client invoices can offer Pay (PAY-04).
Tenancy.with_business(business) do
  unless PaymentAccount.exists?
    PaymentAccount.create!(account_id: "acct_1DemoOaklineLawn", country: "US", details_submitted: true, charges_enabled: true,
                           payouts_enabled: true, synced_at: Time.current, connected_by: owner)
  end
end

# PAY-04: part payments allowed, and $50 of the approved quote's invoice paid online by card
# (recorded as Stripe's notification would; nothing calls Stripe).
business.update!(online_partial_payments: true)
Tenancy.with_business(business) do
  invoice = Invoice.where(status: "partially_paid").order(:id).first
  if invoice && !Payment.exists?(provider_payment_id: "pi_demoOakline0001") && invoice.balance.cents > 5_000
    invoice.record_online_payment!(intent_id: "pi_demoOakline0001", amount_cents: 5_000, currency: invoice.currency, checkout_id: "cs_demoOakline0001",
                                   method_detail: "Visa ending 4242 (Apple Pay)")
  end
end

# PLT-17: one status colour language. A visit in progress this week, so Schedule → Color by
# status shows Scheduled (sky), In progress (info) and Completed side by side, and a failed
# automation step on a job's page (danger, like an undelivered email).
Tenancy.with_business(business) do
  owner = User.find_by!(email: "owner@example.com")
  unless Visit.exists?(status: "in_progress")
    visit = Visit.where(status: "scheduled", scheduled_on: business.today.all_week).order(:scheduled_on, :id).first
    visit&.start!(by: owner)
  end
  job = Job.where(status: "completed").order(:id).first
  if job && !AutomationRun.exists?(status: "failed")
    AutomationRun.create!(rule_name: "Thank the client", trigger: "job_completed", subject: job, run_at: 2.hours.ago, finished_at: 2.hours.ago,
                          status: "failed", log: [ { "action" => "send_template", "result" => "failed", "detail" => "The client has no email address." } ])
  end
end

# PLT-18: a paid invoice (its Balance is "$0.00" in the Invoices list) and a void one (a dash),
# for Grace Chen, whose phone was typed "555.380.3141" and shows as (555) 380-3141.
Tenancy.with_business(business) do
  owner = User.find_by!(email: "owner@example.com")
  client = Client.find_by(display_name: "Grace Chen")
  if client && !Job.exists?(title: "Window washing")
    [ [ "Window washing", :paid ], [ "Holiday lights", :void ] ].each do |title, outcome|
      job = Job.new(client:, property: client.primary_property, created_by: owner, title:)
      job.line_items.build(name: title, quantity: 1, unit: "visit", unit_price: "140")
      job.save!
      job.complete!(by: owner)
      invoice = Invoice.from_job!(job, by: owner).tap { _1.mark_sent!(by: owner, channel: "link") }
      if outcome == :paid
        payment = invoice.record_payment!(by: owner, amount: invoice.total, received_on: business.today, payment_method: "check", reference: "1077")
        invoice.reload.record_refund!(payment, by: owner, kind: "owed_back", amount: "15", refunded_on: business.today, reason: "Two windows couldn't be reached") # PAY-09
      else
        invoice.void!(reason: "Billed twice", by: owner)
      end
    end
  end
end

# NTF-05: late reports, through the same matching and processing as /inbound/email_events (nothing
# is sent). Grace Chen's part-paid hedge invoice was emailed with a CC two days ago (not INV-0003,
# which the help articles picture): the client's mail server later refused it as policy (5.7.1:
# "Couldn't send", without blaming the address; the warning, list badge, timeline and
# notification), and the CC's mailbox didn't exist (in the send history, and blocked). Grace Chen marked her window-washing invoice's email as spam (her
# timeline, and her address blocked). The operator console's home counts them, plus some noise.
Tenancy.with_business(business) do
  owner = User.find_by!(email: "owner@example.com")
  invoice = Invoice.joins(:quote).find_by(quotes: { title: "Hedge trimming" }, status: "partially_paid")
  paid = Invoice.joins(:job).find_by(jobs: { title: "Window washing" })
  if invoice && paid && !EmailEvent.exists?
    reports = [ [ invoice, "bounce", "office@example.com" ], [ paid, "complaint", nil ] ].flat_map do |document, type, cc|
      to = document.client.primary_email&.value || "client@example.com"
      email = EmailMessage.create!(kind: "invoice_sent", to:, related: document)
      InvoiceSend.create!(invoice: document, user: owner, channel: "email", recipient: to, cc:, email_message: email, revision: document.revision,
                          created_at: 2.days.ago)
      email.mark!("sent", at: 2.days.ago, provider_message_id: "seed-#{email.uid}@getshadetree.com")
      [ to, cc ].compact.map do |recipient|
        status, code = type == "bounce" ? (recipient == to ? %w[5.7.1 550] : %w[5.1.1 550]) : [ nil, nil ]
        EmailEventIngress::Event.new(key: "seed-#{email.uid}-#{recipient}", type:, message_id: email.provider_message_id, reference: email.uid,
                                     recipient:, status:, reply_code: code, occurred_at: 1.day.ago)
      end
    end
    reports += [ EmailEventIngress::Event.new(key: "seed-unknown", type: "bounce", message_id: "unknown@relay.example", reference: nil,
                                              recipient: "someone@example.com", status: "5.1.1", reply_code: "550", occurred_at: 1.hour.ago) ]
    reports.each { EmailEvent.receive(_1) }
    EmailEvent.where(processed_at: nil).find_each(&:process!)
  end
end

# ACC-08: a brand-new owner, offered the guided tour on Home with the setup checklist showing.
# The demo owner is offered it too; the demo technician can take the short one from My day.
new_owner = demo_user("new@example.com", "Sam", "Rivera", demo_password)
Business.find_or_create_by!(name: "Rivera Pest Control", owner: new_owner) do |b|
  b.industry = "pest"
  b.timezone = "America/Chicago"
  b.currency = "USD"
end

# PLT-21: Notifications show unread at a glance: two unread (bold, with a dot) above two read
# (muted). Made directly, so nobody is emailed. Rivera Pest Control (new@example.com) is the
# empty business: its Home, My day, Schedule, Automations and Messages show the empty states.
Tenancy.with_business(business) do
  owner = User.find_by!(email: "owner@example.com")
  unless Notification.exists?(user: owner, title: "New request from the website")
    [ [ "new_request", "New request from the website", "Spring cleanup, front and back beds", "/admin/requests", 20.minutes.ago, nil ],
      [ "quote_approved", "Quote Q-0003 approved", "Signed by the client", "/admin/quotes", 3.hours.ago, nil ],
      [ "online_payment", "Invoice I-0001 paid online", "$50.00 by card", "/admin/invoices", 1.day.ago, 1.day.ago ],
      [ "new_request", "New request from a phone call", "Gutter guards", "/admin/requests", 2.days.ago, 2.days.ago ] ].each do |kind, title, body, path, at, read_at|
      Notification.create!(user: owner, kind:, title:, body:, path:, created_at: at, read_at:)
    end
  end
end

# OPS-06: searches the help articles didn't answer, as operators see them at /ops/help.
unless HelpSearchMiss.exists?
  [ "snow plowing contract", "refund a deposit", "refund a deposit", "mileage" ].each { HelpSearchMiss.record(_1) }
end

# OPS-06: a quote whose client asked for changes that haven't been answered yet, for the help
# article on answering them (Fall cleanup above has already been revised and sent again).
Tenancy.with_business(business) do
  owner = User.find_by!(email: "owner@example.com")
  client = Client.find_by(display_name: "Tom Becker")
  if client && !Quote.exists?(title: "Driveway edging")
    quote = Quote.start(client:, created_by: owner)
    quote.title = "Driveway edging"
    quote.sync_line_items([ { "key" => "seed-0", "name" => "Driveway edging", "quantity" => "1", "unit_price" => "180", "taxable" => "1" } ])
    quote.save!
    quote.mark_sent!(by: owner, channel: "link")
    quote.record_response!(:request_changes, link: quote.client_link!, version: quote.lock_version,
                           message: "Could you add the path to the back gate as well?")
  end
end

# PAY-08: "Roof replacement" with a $100 fixed discount: half the roof billed up front as progress
# (sent), then the job completed and its final invoice a draft that credits the $500 before tax
# and applies all $100 of the quote's discount (owner, 2026-11-23). The gutters are still to do.
# Made last, and its send counted before this billing period, so the rest of the demo (numbers,
# the quote allowance) stays as it was.
Tenancy.with_business(business) do
  owner = User.find_by!(email: "owner@example.com")
  client = Client.order(:id).fourth || Client.order(:id).first
  if client && !Quote.exists?(title: "Roof replacement")
    quote = Quote.start(client:, created_by: owner)
    quote.title = "Roof replacement"
    quote.set_discount("amount", "100")
    quote.sync_line_items([ { "key" => "seed-0", "name" => "Roof replacement", "quantity" => "1", "unit_price" => "1000", "taxable" => "1" },
                            { "key" => "seed-1", "name" => "Gutter guards", "quantity" => "1", "unit_price" => "250", "taxable" => "1" } ])
    quote.save!
    quote.mark_sent!(by: owner, channel: "link")
    UsageEvent.where(subject: quote).update_all(occurred_at: 3.months.ago)
    auto = business.auto_create_jobs
    business.update_columns(auto_create_jobs: false)
    quote.record_response!(:approve, by: owner, signer_name: client.display_name, message: "Agreed by phone")
    business.update_columns(auto_create_jobs: auto)
    job = Job.from_quote!(quote.reload, by: owner, picks: { quote.line_items.first.id => "1" })
    early = WorkBilling.bill_progress!(job, by: owner)
    early.line_items.sole.update!(unit_price: "500")
    early.reload.save!
    early.mark_sent!(by: owner, channel: "link")
    job.reload.complete!(by: owner)
    Invoice.from_job!(job.reload, by: owner, discount: "100")
  end
end

# QTE-09: quote progress for clients. The planting is done and billed, 3 of 4 lights are booked, and
# the pergola isn't going ahead, with a note the client sees on their quote page.
Tenancy.with_business(business) do
  owner = User.find_by!(email: "owner@example.com")
  client = Client.order(:id).fifth || Client.order(:id).first
  if client && !Quote.exists?(title: "Garden makeover")
    quote = Quote.start(client:, created_by: owner)
    quote.title = "Garden makeover"
    quote.sync_line_items([ { "key" => "seed-0", "name" => "Planting beds", "quantity" => "1", "unit_price" => "600", "taxable" => "1" },
                            { "key" => "seed-1", "name" => "Garden lights", "quantity" => "4", "unit_price" => "75", "taxable" => "1" },
                            { "key" => "seed-2", "name" => "Pergola", "quantity" => "1", "unit_price" => "1800", "taxable" => "1" } ])
    quote.save!
    # Sent without a send record or usage, so the help pictures' quote counts stay as they were.
    quote.update_columns(status: "sent", sent_at: 3.weeks.ago, sent_by_id: owner.id)
    auto = business.auto_create_jobs
    business.update_columns(auto_create_jobs: false)
    quote.record_response!(:approve, by: owner, signer_name: client.display_name, message: "Agreed on site")
    business.update_columns(auto_create_jobs: auto)
    planting, lights, = quote.line_items.to_a
    planted = Job.from_quote!(quote.reload, by: owner, picks: { planting.id => "1" }).tap { _1.complete!(by: owner) }
    Invoice.from_job!(planted, by: owner).tap { _1.mark_sent!(by: owner, channel: "link") }.client_link!
    lighting = Job.from_quote!(quote.reload, by: owner, picks: { lights.id => "3" })
    lighting.visits.new(scheduled_on: business.today + 15, timing: "anytime", duration_minutes: 120, created_by: owner).schedule!(by: owner, notify_client: false)
    quote.reload.drop_work!("seed-2", note: "You decided to wait until spring. We'll quote it again then.", by: owner)
    quote.client_link!
  end
end

# QTE-10: change orders. Garden makeover has a bird bath added, sent and waiting for the client's
# answer; Backyard trees and gutters has a draft change (two more trees) in the builder.
Tenancy.with_business(business) do
  owner = User.find_by!(email: "owner@example.com")
  garden = Quote.find_by(title: "Garden makeover")
  if garden && garden.change_orders.none?
    order = QuoteChangeOrder.start!(garden, by: owner)
    rows = order.current_line_items.map { { "key" => _1.key } }
    order.assign_rows(rows + [ { "key" => "seed-bird-bath", "name" => "Bird bath", "description" => "Stone, set on a gravel base", "quantity" => "1", "unit_price" => "150", "taxable" => "1" } ])
    order.message = "You asked us to add the bird bath by the new beds."
    order.save!
    order.mark_sent!(by: owner, channel: "link")
  end
  backyard = Quote.find_by(title: "Backyard trees and gutters")
  if backyard && backyard.change_orders.none?
    order = QuoteChangeOrder.start!(backyard, by: owner)
    order.assign_rows(order.current_line_items.map { { "key" => _1.key, "quantity" => (_1.key == "seed-0" ? "12" : _1.quantity_for_form) } })
    order.save!
  end
end

# JOB-10: a repeating quote: monthly lawn treatment, approved, its first visits booked by its series.
Tenancy.with_business(business) do
  owner = User.find_by!(email: "owner@example.com")
  client = Client.order(:id).fourth || Client.order(:id).first
  if client && !Quote.exists?(title: "Monthly lawn treatment")
    quote = Quote.start(client:, property: client.properties.first, created_by: owner)
    quote.title = "Monthly lawn treatment"
    quote.sync_line_items([ { "key" => "seed-0", "name" => "Fertilize and weed control", "quantity" => "1", "unit_price" => "85", "taxable" => "1" } ])
    quote.build_series(frequency: "monthly", starts_on: business.today + 20, ends: "count", occurrences_count: 6, timing: "window",
                       start_time: "08:00", window_end_time: "10:00", duration_minutes: 60)
    quote.save!
    # Sent without a send record or usage, so the help pictures' quote counts stay as they were.
    quote.update_columns(status: "sent", sent_at: 2.weeks.ago, sent_by_id: owner.id)
    quote.record_response!(:approve, by: owner, signer_name: client.display_name, message: "Agreed by phone")
    quote.client_link!
  end
end

# JOB-10: a draft being set up to repeat weekly, for the builder's help picture.
Tenancy.with_business(business) do
  owner = User.find_by!(email: "owner@example.com")
  client = Client.order(:id).fourth || Client.order(:id).first
  if client && !Quote.exists?(title: "Weekly mowing")
    quote = Quote.start(client:, property: client.properties.first, created_by: owner)
    quote.title = "Weekly mowing"
    quote.sync_line_items([ { "key" => "seed-0", "name" => "Mow, edge and blow", "quantity" => "1", "unit_price" => "45", "taxable" => "1" } ])
    quote.build_series(frequency: "weekly", starts_on: business.today + 5, ends: "never", timing: "window", start_time: "09:00", window_end_time: "12:00",
                       duration_minutes: 45, crew_ids: [ owner.id ])
    quote.save!
  end
end

# PAY-07: deposits. A kitchen deck took a 30% deposit, paid by check before any work was booked.
Tenancy.with_business(business) do
  owner = User.find_by!(email: "owner@example.com")
  client = Client.order(:id).fourth || Client.order(:id).first
  if client && !Quote.exists?(title: "Cedar deck")
    quote = Quote.start(client:, created_by: owner)
    quote.title = "Cedar deck"
    quote.sync_line_items([ { "key" => "seed-0", "name" => "Cedar deck, 12 × 16 ft", "quantity" => "1", "unit_price" => "4200", "taxable" => "1" },
                            { "key" => "seed-1", "name" => "Railings", "quantity" => "24", "unit_price" => "45", "taxable" => "1" } ])
    quote.save!
    quote.update_columns(status: "sent", sent_at: 2.weeks.ago, sent_by_id: owner.id)
    auto = business.auto_create_jobs
    business.update_columns(auto_create_jobs: false)
    quote.record_response!(:approve, by: owner, signer_name: client.display_name, message: "Approved by phone")
    business.update_columns(auto_create_jobs: auto)
    deposit = QuoteDeposits.take!(quote.reload, kind: "percent", value: "30", by: owner)
    deposit.mark_sent!(by: owner, channel: "link")
    deposit.record_payment!(by: owner, amount: deposit.reload.balance.to_s, received_on: business.today - 3, payment_method: "check")
    deposit.client_link!
    quote.client_link!
  end
end

# JOB-11: time tracking. "Pruning by the hour" (5 hours at $80) is under way today: Marcus timed
# 7:05 to 8:20 and has his timer running again since 8:30; the owner's typed 7:00 to 8:41 was
# corrected once by Priya, so its history shows.
Tenancy.with_business(business) do
  owner = User.find_by!(email: "owner@example.com")
  tech = User.find_by(email: "tech@example.com")
  priya = User.find_by(email: "admin@example.com")
  client = Client.order(:id).second || Client.order(:id).first
  if tech && client && !Quote.exists?(title: "Pruning by the hour")
    quote = Quote.start(client:, created_by: owner)
    quote.title = "Pruning by the hour"
    quote.sync_line_items([ { "key" => "seed-0", "name" => "Tree pruning", "quantity" => "5", "unit" => "hour", "unit_price" => "80", "taxable" => "1" },
                            { "key" => "seed-1", "name" => "Haul away branches", "quantity" => "1", "unit" => "visit", "unit_price" => "60", "taxable" => "1" } ])
    quote.save!
    quote.mark_sent!(by: owner, channel: "link")
    auto = business.auto_create_jobs
    business.update_columns(auto_create_jobs: false)
    quote.record_response!(:approve, by: owner, signer_name: client.display_name, message: "Agreed by phone")
    business.update_columns(auto_create_jobs: auto)
    job = Job.from_quote!(quote.reload, by: owner)
    visit = job.visits.new(scheduled_on: business.today, timing: "exact", start_time: "07:00", duration_minutes: 300,
                           assignee_ids: [ tech.id, owner.id ], created_by: owner).tap { _1.schedule!(by: owner, notify_client: false) }
    visit.update_columns(status: "in_progress", started_at: business.local_time(business.today, "07:00"))
    job.refresh_status!
    # Typed time can't end in the future: early in the day, the morning moves back to end now.
    late = [ visit.time_zone.parse("#{business.today} 08:41") - Time.current.change(sec: 0), 0 ].max
    at = ->(clock) { visit.time_zone.parse("#{business.today} #{clock}") - late }
    TimeTracking.add!(visit, user: tech, by: tech, started_at: at.("07:05"), stopped_at: at.("08:20"))
    typed = TimeTracking.add!(visit, user: owner, by: owner, started_at: at.("07:00"), stopped_at: at.("08:30"))
    TimeTracking.edit!(typed, by: priya || owner, started_at: at.("07:00"), stopped_at: at.("08:41"), line: typed.job_line_item)
    running = TimeEntry.create!(job:, visit:, user: tech, job_line_item: typed.job_line_item, started_at: at.("08:30"), source: "timer", created_by: tech)
    running.changes_made.create!(user: tech, action: "started")
  end
end

# #625: storage use for the demo businesses (the daily run keeps it current), and a clean-up in the
# demo business's history.
Tenancy.across_businesses(reason: "seeds: storage") do
  StorageUsage.reconcile_all!
  business = Business.find_by(name: "Oakline Lawn & Landscape")
  if business && !StorageCleanup.exists?(business:)
    Tenancy.with_business(business) do
      StorageCleanup.create!(kind: "retention", files_count: 12, bytes: 38.megabytes, retention_days: 1095, created_at: 3.days.ago)
    end
  end
end

# NTF-06: texts, as the console shows them. Nothing is sent in development. A reply from a client of
# one business, one that two businesses could claim, and some junk in the quarantine.
unless IncomingText.exists?
  seeded = lambda do |of, number, kind, body, at, **rest|
    Tenancy.with_business(of) { TextMessage.create!(number:, kind:, body:, status: "sent", attempted_at: at, sent_at: at, created_at: at, **rest) }
  end
  other = Business.where.not(id: business.id).order(:id).first
  seeded.call(business, "2155550142", "visit_reminder", "Your visit is tomorrow at 9 am. Reply STOP to stop texts.", 5.hours.ago)
  seeded.call(business, "2155550143", "visit_reminder", "Your visit is tomorrow at 1 pm. Reply STOP to stop texts.", 4.hours.ago)
  seeded.call(other, "2155550143", "on_my_way", "We're on our way.", 26.hours.ago) if other
  seeded.call(business, "2155550144", "visit_reminder", "Your visit is on Friday.", 3.hours.ago, status: "not_sent", reason: "refused", failed_at: 3.hours.ago, sent_at: nil)
  # NTF-07: the demo business has texts, and its first client with a number agreed to them.
  business.update!(plan_overrides: business.plan_overrides.deep_merge("features" => { "sms" => true }))
  Tenancy.with_business(business) do
    client = Client.active.joins(:contact_methods).where(client_contact_methods: { kind: "phone" }).order(:id).detect { ClientTexting.new(_1).numbers.any? }
    TextConsent.give!(client, number: ClientTexting.new(client).numbers.keys.first, source: "staff", how: "phone", wording: TextConsent::STAFF_WORDING, by: business.owner) if client
  end
  [ [ "+12155550142", "Thanks, see you then", 4.hours.ago ], [ "+12155550143", "Can we make it an hour later?", 2.hours.ago ],
    [ "7726", "Your plan renews tomorrow.", 1.day.ago ], [ "+13025550187", "You won! Claim your gift card today", 3.hours.ago ] ].each do |sender, body, received_at|
    IncomingText.receive(sender:, body:, received_at:)
  end
end
