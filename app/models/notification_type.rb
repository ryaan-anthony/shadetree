# NTF-02: the kinds of team notification, who gets each, and whether it's emailed by default.
# Every feature raises its notifications through NotificationType.deliver:
#
#   NotificationType.deliver("quote_approved", business:, subject: quote, actor: nil,
#                            title: "Maria Lopez approved Q-0042", body: "$1,240.00",
#                            path: admin_quote_path(quote),
#                            email: ->(user) { QuoteActivityMailer.with(...).responded })
#
# Each member gets the in-app notification; those who want the type by email (their choice in
# Settings, or the type's default) and have confirmed their account also get the email. The
# person who did it is left out. Without `email:`, the email is a short NotificationMailer
# notice with the title and a link.
#
# Delivery happens once the surrounding transaction commits (so a change that's rolled back
# notifies nobody, and emails never go out before their notification exists), and it never
# raises: a notification problem is reported, but can't break or undo what was done.
#
# Adding a type: add a Definition below (kind, the label and hint shown in each member's email
# settings, the permission its recipients need, and the email default), then call deliver
# where it happens. For events about one person's work, like a visit assigned to them (JOB-02),
# define the type with `audience: :named` and pass `to:` with the users; the permission then
# only decides whose settings list it.
class NotificationType
  # danger: PLT-17's one severity per event: an undelivered email shows the danger icon.
  # settable: false keeps a type off Email settings: it's in-app only, its email always going out
  # another way (#622: the billing email that lists a smaller plan's changes goes to every Owner).
  Definition = Data.define(:kind, :label, :hint, :permission, :email_by_default, :icon, :audience, :danger, :settable) do
    def initialize(audience: :permission, danger: false, settable: true, **) = super
    def named? = audience == :named
  end

  ALL = [
    Definition.new(kind: "new_request", label: "New requests", hint: "Someone sends your request form.",
                   permission: :office, email_by_default: true, icon: "inbox"),
    Definition.new(kind: "quote_viewed", label: "Quote opened", hint: "The first time a client opens a quote.",
                   permission: :office, email_by_default: false, icon: "eye"),
    Definition.new(kind: "quote_approved", label: "Quote approved", hint: "By the client, or recorded by a teammate.",
                   permission: :office, email_by_default: true, icon: "check-circle"),
    Definition.new(kind: "quote_declined", label: "Quote declined", hint: "With the client's reason, if they gave one.",
                   permission: :office, email_by_default: true, icon: "x-circle"),
    # QTE-07: a teammate who drafts but doesn't send hands a quote to the office.
    Definition.new(kind: "quote_ready_for_review", label: "A quote is ready to check", hint: "A teammate marks a quote they drafted ready for you to send.",
                   permission: :office, email_by_default: true, icon: "check-square"),
    Definition.new(kind: "quote_changes_requested", label: "Changes requested", hint: "A client asks for changes to a quote.",
                   permission: :office, email_by_default: true, icon: "edit-3"),
    # QTE-10: a client approved a change order that can't apply as things stand now (billing moved on).
    Definition.new(kind: "change_order_blocked", label: "A change couldn't apply", hint: "A client approves a change order that can't apply as things stand, so you can sort it out.",
                   permission: :office, email_by_default: true, icon: "alert-triangle", danger: true),
    # QA #274: a client email the mail server refused or that couldn't be sent, so it's resent.
    Definition.new(kind: "email_not_delivered", label: "Client email not delivered", hint: "A quote, invoice or other email to a client is refused or can't be sent.",
                   permission: :office, email_by_default: true, icon: "alert-triangle", danger: true),
    # #582: a teammate adds a catalog service at its price from a visit; it changes what's billed.
    Definition.new(kind: "site_line_priced", label: "Priced work added on site", hint: "A teammate adds a service from a visit, at its price in Services & prices.",
                   permission: :office, email_by_default: false, icon: "plus-circle"),
    Definition.new(kind: "invoice_viewed", label: "Invoice opened", hint: "The first time a client opens an invoice.",
                   permission: :office, email_by_default: false, icon: "eye"),
    # PAY-04: a client paid online, a payment disputed with the card issuer, and invoices to look at.
    Definition.new(kind: "online_payment", label: "Online payments", hint: "A client pays an invoice online.",
                   permission: :office, email_by_default: true, icon: "dollar-sign"),
    Definition.new(kind: "payment_disputed", label: "Payment disputes", hint: "A client disputes an online payment with their bank.",
                   permission: :office, email_by_default: true, icon: "alert-triangle"),
    Definition.new(kind: "payment_attention", label: "Payments needing attention", hint: "An invoice is overpaid online, has a refund to review, or awaits payment again after a lost dispute.",
                   permission: :office, email_by_default: true, icon: "alert-circle"),
    Definition.new(kind: "invitation_accepted", label: "Someone joins the team", hint: "An invitation you or a teammate sent is accepted.",
                   permission: :manage_team, email_by_default: false, icon: "user-plus"),
    # BIL-05 (#579): a smaller plan took effect and the team was brought within it.
    # #622: also automations paused and locations made inactive. In-app only: the billing email
    # (BillingMailer#plan_lowered) always goes to every Owner, so it isn't on Email settings.
    Definition.new(kind: "team_limit_applied", label: "Changes to fit your plan", hint: "A smaller plan deactivates people, pauses automations or makes locations inactive.", settable: false,
                   permission: :billing, email_by_default: true, icon: "users"),
    # NTF-07: to Owners, at 80% of the month's texts and when they're gone.
    Definition.new(kind: "text_allowance", label: "Texts running out", hint: "You've used most, or all, of this month's texts.",
                   permission: :billing, email_by_default: true, icon: "message-square"),
    # NTF-08: a client texts back; and to a technician, one on their visit today.
    Definition.new(kind: "text_received", label: "A client texts", hint: "One notice until someone reads it, or an hour later.",
                   permission: :office, email_by_default: true, icon: "message-square"),
    Definition.new(kind: "visit_text_received", label: "A client on your visit texts", hint: "On the day of the visit.",
                   permission: :field_work, email_by_default: true, icon: "message-square", audience: :named),
    # JOB-02: to the people going on a visit.
    Definition.new(kind: "visit_assigned", label: "You're put on a visit", hint: "A visit is booked with you on it, or you're added to one.",
                   permission: :field_work, email_by_default: true, icon: "calendar", audience: :named),
    Definition.new(kind: "visit_changed", label: "A visit you're on changes", hint: "It moves, its instructions change, or you're taken off it.",
                   permission: :field_work, email_by_default: true, icon: "clock", audience: :named),
    # CLI-07: to the person a request is assigned to follow up (any role).
    Definition.new(kind: "request_assigned", label: "A request is given to you", hint: "A request is assigned to you to follow up, with its day.",
                   permission: Permissions::CATALOG.keys, email_by_default: true, icon: "inbox", audience: :named),
    Definition.new(kind: "request_changed", label: "A request you have changes", hint: "Its follow-up moves or changes, or it's taken off you.",
                   permission: Permissions::CATALOG.keys, email_by_default: true, icon: "clock", audience: :named),
    # JOB-06: to whoever assigned a request, when the assignee marks the follow-up done.
    Definition.new(kind: "request_follow_up_done", label: "A follow-up you gave is done", hint: "Someone you gave a request to did the site visit or call.",
                   permission: :office, email_by_default: true, icon: "check-circle", audience: :named),
    # JOB-04 (#496): "All visits done"; the kind keeps its first name (stored email choices).
    Definition.new(kind: "job_ready_to_invoice", label: "All visits done", hint: "The last visit on a job is done, so it's ready to complete and bill.",
                   permission: :office, email_by_default: true, icon: "check-circle"),
    Definition.new(kind: "series_failed", label: "Repeating visits not booked", hint: "The next visits of a repeating quote or job couldn't be booked (told once until it works again).", # JOB-10, JOB-13
                   permission: :office, email_by_default: true, icon: "alert-triangle", danger: true),
    # JOB-11: to the person whose timer is still running once the day's hours are over.
    Definition.new(kind: "timer_running", label: "Your timer is still running", hint: "At the end of the business's hours, if you forgot to stop it.",
                   permission: :field_work, email_by_default: false, icon: "clock", audience: :named),
    Definition.new(kind: "visit_cancelled", label: "A visit you're on is cancelled", hint: "With the reason, if one was given.",
                   permission: :field_work, email_by_default: true, icon: "x-circle", audience: :named),
    Definition.new(kind: "automation", label: "Automation notices", hint: "An automation's “notify the team” step.", # NTF-04
                   permission: %i[office schedule], email_by_default: true, icon: "zap", audience: :named),
    # INS-02: to the person who asked for a full export.
    Definition.new(kind: "data_export_ready", label: "Your data export is ready", hint: "The zip of everything you asked for, or why it couldn't be made.",
                   permission: :export_data, email_by_default: true, icon: "download", audience: :named),
    # CLI-06: to the person who started a client import.
    Definition.new(kind: "client_import_finished", label: "Your client import finishes", hint: "How many were added, skipped or couldn't be.",
                   permission: :office, email_by_default: true, icon: "upload", audience: :named),
    # ACC-09: to a member whose profile a teammate changed.
    Definition.new(kind: "profile_changed", label: "Your profile is changed", hint: "A teammate changes your photo, title, bio or work phone.",
                   permission: Permissions::CATALOG.keys, email_by_default: false, icon: "user", audience: :named),
    # OPS-05: to the person who asked Shadetree for help.
    Definition.new(kind: "support_reply", label: "Shadetree support replies", hint: "An answer, or a ticket closed, on a question you asked us.",
                   permission: Permissions::CATALOG.keys, email_by_default: true, icon: "life-buoy", audience: :named)
  ].index_by(&:kind).freeze

  TEXTS = %w[text_allowance text_received visit_text_received].freeze # shown once texts are on sale (NTF-07)

  class UnknownKind < ArgumentError; end

  def self.kinds = ALL.keys
  def self.fetch(kind) = ALL.fetch(kind.to_s) { raise UnknownKind, "No notification type #{kind.inspect}" }

  # The types a member can receive, for their settings.
  # The types a member chooses emails for on Email settings.
  def self.for(membership) = ALL.values.select { _1.settable && allowed?(membership, _1) && (!_1.kind.in?(TEXTS) || TextPolicy.offered?(membership.business)) }

  # A type's permission, or any one of several (NTF-04's notices go to office or schedule staff).
  def self.allowed?(membership, type) = Array(type.permission).any? { membership.can?(_1) }

  def self.deliver(kind, business:, title:, path:, subject: nil, body: nil, actor: nil, to: nil, email: nil)
    type = fetch(kind)
    raise ArgumentError, "#{kind} is for named people: pass to:" if type.named? && to.nil?
    raise ArgumentError, "#{kind} goes by permission: don't pass to:" if !type.named? && to

    ActiveRecord.after_all_transactions_commit do
      recipients(type, business, to:, actor:).each do |membership|
        deliver_to(membership, type, business, email:, subject:, actor:, title:, body:, path:)
      end
    end
  end

  def self.recipients(type, business, to:, actor:)
    memberships = business.business_users.active.includes(:user).to_a
    named = to && Array(to).to_set(&:id)
    memberships = named ? memberships.select { named.include?(_1.user_id) && allowed?(_1, type) } : memberships.select { allowed?(_1, type) }
    memberships.reject { _1.user_id == actor&.id }
  end

  def self.deliver_to(membership, type, business, email:, **attributes)
    Tenancy.with_business(business) do
      next if Notification.repeat?(membership.user, type.kind, attributes) # #588 (E-MAIL-32): not twice in a few minutes
      notification = Notification.create!(user: membership.user, kind: type.kind, **attributes)
      next if email == false # in-app only: the caller emails its own way
      next unless membership.email_notification?(type.kind) && membership.user.confirmed?

      (email ? email.call(membership.user) : NotificationMailer.with(notification_id: notification.id, business_id: business.id).notice).deliver_later
    end
  rescue StandardError => e
    Rails.error.report(e, context: { notification_kind: type.kind, user_id: membership.user_id })
  end
  private_class_method :recipients, :deliver_to
end
