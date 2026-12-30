# PLT-17: one colour language. A tone means one thing everywhere, and every status pill on staff
# pages takes its tone from MAP, so a status looks the same on its own page, in lists, on the
# client page, on Home, in My day and in Notifications. The style guide shows the whole map.
#
#   status_badge(:request, request.status, request.status_label)
#   status_tone(:invoice, "partially_paid") # => :info
#
# Each pill says its status in words too, so colour is never the only signal. A new status goes
# here first (StatusHelperTest fails until it does).
module StatusHelper
  MEANINGS = { success: "Done or money in", info: "Waiting on someone else", warning: "Needs you",
               neutral: "Not started or closed", danger: "Failed or overdue" }.freeze

  # type => { status => [tone, label] }. Labels are the staff pages' words (the tests keep them
  # in step with the models'). The owner's map, 2026-11-22; visits, runs, tickets and the meter
  # kept their tones (#332). The pills listed after the meter follow the same meanings (owner,
  # 2026-11-23): an email sent is waiting on the client, a new import row is neutral, a dispute
  # won or prevented is money kept, an inquiry closed is closed.
  MAP = {
    quote: { "draft" => [ :neutral, "Draft" ], "sent" => [ :info, "Sent" ], "changes_requested" => [ :warning, "Changes requested" ],
             "approved" => [ :success, "Approved" ], "declined" => [ :danger, "Declined" ], "expired" => [ :neutral, "Expired" ],
             "closed" => [ :neutral, "Closed" ], "archived" => [ :neutral, "Archived" ], "update_requested" => [ :warning, "Update requested" ],
             "ready_for_review" => [ :warning, "Ready for review" ] }, # QTE-07: a crew member's draft for the office to check (#590)
    # QTE-09: where a quote line's work stands, on the client's quote page and the staff quote page.
    work: { "to_do" => [ :neutral, "To do" ], "booked" => [ :info, "Booked" ], "done" => [ :success, "Done" ], "billed" => [ :success, "Billed" ],
            "not_going_ahead" => [ :neutral, "Not going ahead" ] },
    # QTE-10: a change order, in the colours a quote's answer has.
    change_order: { "draft" => [ :neutral, "Draft" ], "sent" => [ :info, "Waiting for the client" ], "approved" => [ :success, "Approved" ],
                    "declined" => [ :danger, "Declined" ], "expired" => [ :neutral, "Expired" ], "withdrawn" => [ :neutral, "Withdrawn" ],
                    "applied" => [ :success, "Applied" ] },
    # JOB-11: a time entry still counting (waiting on the person), or one stopped at 12 hours.
    time_entry: { "running" => [ :info, "Running" ], "check_time" => [ :warning, "Check this time" ] },
    job: { "unscheduled" => [ :warning, "Unscheduled" ], "scheduled" => [ :info, "Scheduled" ], "in_progress" => [ :info, "In progress" ],
           "completed" => [ :success, "Completed" ], "cancelled" => [ :neutral, "Cancelled" ] },
    visit: { "scheduled" => [ :info, "Scheduled" ], "in_progress" => [ :info, "In progress" ], "completed" => [ :success, "Completed" ],
             "cancelled" => [ :neutral, "Cancelled" ] },
    invoice: { "draft" => [ :neutral, "Draft" ], "sent" => [ :info, "Sent" ], "partially_paid" => [ :info, "Partly paid" ],
               "paid" => [ :success, "Paid" ], "void" => [ :neutral, "Void" ], "overdue" => [ :danger, "Overdue" ],
               "refunded" => [ :neutral, "Refunded" ], "partly_refunded" => [ :neutral, "Partly refunded" ], "refund_review" => [ :warning, "Refund to review" ] }, # PAY-09
    request: { "new" => [ :warning, "New" ], "in_progress" => [ :warning, "In progress" ], "quoted" => [ :success, "Quoted" ], "job_created" => [ :success, "Job made" ],
               "archived" => [ :neutral, "Archived" ] },
    follow_up: { "done" => [ :success, "Done" ], "overdue" => [ :danger, "Overdue" ] },
    automation: { "on" => [ :success, "On" ], "off" => [ :neutral, "Off" ], "paused" => [ :warning, "Paused" ] }, # #622: paused over the plan's limit
    automation_run: { "scheduled" => [ :info, "Waiting" ], "done" => [ :success, "Done" ], "skipped" => [ :neutral, "Skipped" ],
                      "failed" => [ :danger, "Didn't finish" ] },
    support_ticket: { "open" => [ :info, "Open" ], "waiting" => [ :warning, "Waiting on you" ], "resolved" => [ :success, "Resolved" ] },
    quota: { "ok" => [ :neutral, "Within the limit" ], "approaching" => [ :warning, "Nearly used" ], "blocked" => [ :danger, "Limit reached" ] },
    # A client email (NTF-01's record): one that didn't arrive is danger wherever it shows.
    email: { "queued" => [ :neutral, "Sending" ], "held" => [ :warning, "Held for a quick check" ], "held_daily" => [ :warning, "Goes out tomorrow" ], "sent" => [ :info, "Sent" ], "bounced" => [ :danger, "Address refused" ],
             "failed" => [ :danger, "Couldn't send" ], "suppressed" => [ :danger, "Not sent: address blocked" ], "complained" => [ :danger, "Marked as spam" ],
             "pending" => [ :info, "Waiting" ], "not_delivered" => [ :danger, "Email not delivered" ] },
    # NTF-07: whether a client gets texts.
    texting: { "on" => [ :success, "Texts on" ], "not_asked" => [ :neutral, "Not asked about texts" ], "stopped" => [ :neutral, "Texts stopped" ], "no_number" => [ :neutral, "No texts" ] },
    payment: { "refunded" => [ :warning, "Refunded" ], "partly_refunded" => [ :warning, "Partly refunded" ], "open" => [ :danger, "Disputed" ],
               "won" => [ :success, "Dispute won" ], "lost" => [ :danger, "Dispute lost" ], "closed" => [ :neutral, "Inquiry closed" ],
               "prevented" => [ :success, "Dispute prevented" ] },
    payment_account: { "active" => [ :success, "Active" ], "pending_verification" => [ :info, "Pending verification" ],
                       "onboarding_incomplete" => [ :warning, "Setup not finished" ], "restricted" => [ :danger, "Restricted" ] },
    client_import_row: { "new" => [ :neutral, "New" ], "duplicate" => [ :warning, "Matches a client" ], "invalid" => [ :danger, "Won't import" ] },
    # JOB-10: one visit of a repeating quote's series.
    occurrence: { "done" => [ :success, "Done" ], "upcoming" => [ :info, "Booked" ], "visited" => [ :info, "Visit done" ], "planned" => [ :neutral, "Not booked yet" ],
                  "skipped" => [ :neutral, "Skipped" ], "missed" => [ :warning, "Missed" ], "cancelled" => [ :neutral, "Cancelled" ] }
  }.freeze

  # The record types, as the style guide names them.
  TYPE_NAMES = { quote: "Quotes", work: "Quote work (QTE-09)", change_order: "Change orders (QTE-10)", time_entry: "Time entries (JOB-11)", job: "Jobs", visit: "Visits", invoice: "Invoices", request: "Requests", follow_up: "Request follow-ups",
                 automation: "Automations", automation_run: "Automation runs", support_ticket: "Support tickets", quota: "Quota meter (BIL-06)",
                 email: "Client emails", texting: "Texts to a client (NTF-07)", payment: "Payments", payment_account: "Payments account", client_import_row: "Client import rows", occurrence: "Repeating visits (JOB-10)" }.freeze

  def status_tone(type, status) = MAP.fetch(type).fetch(status.to_s).first

  # One severity per event: an undelivered email, a failed payment or a failed automation step
  # is shown with the danger icon, colour and words wherever it appears (a pill where it's a
  # status, this inline flag in a sentence or a list of sends).
  def danger_flag(text = "Email not delivered", **attributes)
    tag.span(safe_join([ icon("alert-triangle", class: "mr-1 inline size-4 align-text-bottom"), text ]),
             class: [ "font-medium text-danger", attributes.delete(:class) ].compact.join(" "), **attributes)
  end

  # A status pill from the map. label: the words, when they say more than the map's (a count,
  # a name); data-status names the entry, for the design-system check.
  def status_badge(type, status, label = nil, **attributes)
    tone, default = MAP.fetch(type).fetch(status.to_s)
    badge(label || default, tone:, data: { status: "#{type}:#{status}" }, **attributes)
  end
end
