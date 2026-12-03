# Every email the product sends, in one place (08-notifications R10). A message type is
# added here before any code sends it; EmailMessage#kind must be one of these keys, and the
# development previews (/rails/mailers) cover each one that exists.
module EmailCatalog
  Entry = Data.define(:kind, :name, :recipient, :trigger, :spec, :client_facing)

  ENTRIES = [
    # kind, name, recipient, trigger, owning spec, client-facing?
    [ "test_message", "Test email", "Owner/Admin", "Send me a test email (branding settings)", "NTF-01", true ],
    [ "request_received", "Request received", "Client", "A client submits the request form", "CLI-03", true ],
    [ "new_request", "New request", "Team", "A client submits the request form", "CLI-03", false ],
    [ "quote_sent", "Quote sent", "Client", "Staff send a quote", "QTE-04", true ],
    [ "quote_approved", "Quote approved", "Client", "A client approves a quote", "QTE-05", true ],
    [ "quote_change_order", "Change order", "Client", "Staff send a change to an approved quote", "QTE-10", true ],
    [ "quote_updated", "Your quote was updated", "Client", "Staff lower an approved quote (a change that only reduces it)", "QTE-10", true ],
    [ "quote_activity", "Quote viewed / approved / declined / changes requested", "Team", "A client acts on a quote", "QTE-05", false ],
    [ "visit_scheduled", "Visit booked", "Client", "Staff book one or more visits", "JOB-05", true ],
    [ "visit_schedule", "Your schedule", "Client", "A repeating quote's visits start", "JOB-10", true ],
    [ "visit_changed", "Visit moved (or several changes)", "Client", "Staff move a visit, or make mixed changes", "JOB-05", true ],
    [ "visit_cancelled", "Visit cancelled", "Client", "Staff cancel a visit or its job", "JOB-05", true ],
    [ "visit_reschedule", "Please pick a new time", "Client", "Staff ask the client to reschedule a visit booked when they're closed", "CAT-06", true ],
    [ "visit_reminder", "Visit reminder", "Client", "The day before a visit", "JOB-05", true ],
    [ "visit_on_the_way", "On my way", "Client", "Someone going on a visit taps On my way", "JOB-12", true ],
    [ "visit_on_the_way_update", "Updated arrival time", "Client", "The arrival time changes by 10+ minutes from the one emailed", "JOB-12", true ],
    [ "visit_assigned", "Visit assigned / changed", "Technician", "A visit is assigned or changed", "JOB-02", false ],
    [ "invoice_sent", "Invoice sent", "Client", "Staff send an invoice", "PAY-02", true ],
    [ "payment_receipt", "Payment receipt", "Client", "A payment succeeds, or staff record one and choose to send it", "PAY-04, PAY-05", true ],
    [ "payment_removed", "Payment removed", "Client", "Staff delete a payment the client was sent a receipt for", "PAY-05", true ],
    [ "invoice_paid", "Invoice paid", "Team", "An invoice is paid", "PAY-04, PAY-05", false ],
    [ "team_invitation", "Team invitation", "Invitee", "An owner or admin invites someone", "ACC-03", false ],
    [ "invitation_withdrawn", "Invitation withdrawn", "Invitee", "A smaller plan leaves no place for a pending invitation", "BIL-05", false ],
    [ "automated_message", "Automated message", "Client", "An automation sends one of the business's templates", "NTF-04", true ]
  ].map { Entry.new(*_1) }.freeze

  def self.all = ENTRIES
  def self.kinds = ENTRIES.map(&:kind)
  def self.find(kind) = ENTRIES.find { _1.kind == kind.to_s } || raise(ArgumentError, "No email type #{kind.inspect} in EmailCatalog")
end
