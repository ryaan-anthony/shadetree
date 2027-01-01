# A quote's activity history for staff (QTE-06), newest first, from the records each step
# already keeps: the quote (created), its sends, its client links' views and requests, the
# client's responses, and QuoteEvent for staff actions nothing else records. Views are
# grouped between other events ("Viewed 3 times") so a busy quote stays readable.
#
#   QuoteActivity.for(quote) # => [QuoteActivity::Entry, ...]
class QuoteActivity
  # `since` is the first of a run of views ("Viewed 3 times, Nov 9 to Nov 11").
  Entry = Data.define(:at, :icon, :title, :detail, :since) do
    def initialize(at:, icon:, title:, detail: nil, since: nil) = super
  end

  def self.for(quote) = new(quote).entries

  def initialize(quote)
    @quote = quote
  end

  def entries
    (created + sends + responses + change_order_answers + events + update_request + expiry + grouped_views(others_at: (sends + responses + events).map(&:at)))
      .sort_by { [ _1.at, _1.title ] }.reverse
  end

  private

  attr_reader :quote

  def created
    duplicated = quote.events.find { _1.kind == "duplicated" }
    by = " by #{quote.created_by.full_name}" if quote.created_by
    title = duplicated ? "Duplicated from #{duplicated.data["from"]}#{by}" : "Created#{by}"
    [ Entry.new(at: quote.created_at, icon: "file-plus", title:) ]
  end

  def sends
    approved_at = quote.approval&.created_at
    quote.sends.includes(:user, :email_message).map do |send|
      by = " by #{send.user.full_name}" if send.user
      what = send.revision > 1 ? "Revision #{send.revision}" : nil
      title = if approved_at && send.created_at > approved_at # #289: only copies go out after the approval
        "Copy of approved quote #{{ "email" => "emailed to #{send.recipient}", "text" => "opened as a text to #{send.recipient}" }.fetch(send.channel, "sent as a link")}#{by}"
      elsif send.channel == "email" then "#{what || "Emailed"}#{" emailed" if what} to #{send.recipient}#{by}"
      elsif send.channel == "text" then "#{what ? "#{what} opened" : "Opened"} as a text to #{send.recipient}#{by}" # NTF-09
      else "#{what ? "#{what} sent as a link" : "Link copied"}#{by}"
      end
      detail = "Not delivered: #{send.email_message.error.presence || send.email_message.status_label.downcase}" if send.email_message&.problem?
      Entry.new(at: send.created_at, icon: "send", title:, detail:)
    end
  end

  def responses
    quote.responses.includes(:recorded_by).map do |response|
      title = if response.on_behalf?
        "Marked approved by #{response.recorded_by&.full_name || "a former member"} for #{response.signer_name}"
      elsif response.approved? then "Approved by #{response.signer_name}"
      else "#{response.label} by the client"
      end
      Entry.new(at: response.created_at, icon: RESPONSE_ICONS.fetch(response.kind), title:, detail: response.message)
    end
  end
  # QTE-10: the client's answers to change orders.
  def change_order_answers
    QuoteResponse.where(quote_id: quote.id).where.not(change_order_id: nil).includes(:change_order).map do |response|
      title = response.approved? ? "Change order #{response.change_order.number} approved by #{response.signer_name}" : "Change order #{response.change_order.number} declined by the client"
      Entry.new(at: response.created_at, icon: RESPONSE_ICONS.fetch(response.kind), title:, detail: response.message)
    end
  end

  RESPONSE_ICONS = { "approved" => "check-circle", "declined" => "x-circle", "changes_requested" => "message-square" }.freeze

  def events
    quote.events.includes(:user).filter_map do |event|
      by = " by #{event.actor_label}" if event.user
      case event.kind
      when "archived" then Entry.new(at: event.occurred_at, icon: "archive", title: "Archived#{by}")
      when "unarchived" then Entry.new(at: event.occurred_at, icon: "rotate-ccw", title: "Restored from the archive#{by}")
      when "expiry_extended"
        from = event.data["from"] ? " from #{I18n.l(Date.parse(event.data["from"]))}" : ""
        Entry.new(at: event.occurred_at, icon: "calendar", title: "Valid-until date moved#{from} to #{I18n.l(Date.parse(event.data["to"]))}#{by}")
      when "ready_for_review" then Entry.new(at: event.occurred_at, icon: "check-square", title: "Marked ready for review#{by}") # QTE-07
      when "sent_without_review" then without_review(event, by) # QTE-08
      when "revised" then Entry.new(at: event.occurred_at, icon: "edit-3", title: "Revision #{event.data["revision"]} started#{by}")
      when "repriced" then Entry.new(at: event.occurred_at, icon: "tag", title: "#{Array(event.data["changed"]).join(" and ").capitalize} set for #{event.data["location"]}#{by}")
      # QTE-10: change orders.
      when "change_order_sent"
        how = event.data["channel"] == "email" ? "emailed" : "sent as a link"
        Entry.new(at: event.occurred_at, icon: "send", title: "Change order #{event.data["number"]} #{"sent again, " if event.data["again"]}#{how}#{by}")
      when "change_order_applied"
        order = quote.change_orders.find { _1.number == event.data["number"].to_i }
        Entry.new(at: event.occurred_at, icon: "edit-3", title: "Change order #{event.data["number"]} applied#{by}", detail: order&.summary&.join("\n"))
      when "change_order_withdrawn" then Entry.new(at: event.occurred_at, icon: "x", title: "Change order #{event.data["number"]} withdrawn#{by}")
      when *SERIES_KINDS then series_entry(event, by) # JOB-10
      end
    end
  end

  SERIES_KINDS = %w[series_started series_jobs_made series_missed series_schedule_emailed series_schedule_not_emailed occurrence_skipped series_stopped series_failed].freeze

  # JOB-10: the series' history, with what was held back.
  def series_entry(event, by)
    data = event.data
    day = ->(iso) { I18n.l(Date.iso8601(iso), format: :short) }
    title, icon, detail = case event.kind
    when "series_started" then [ "Visits started: #{data["summary"]}", "repeat", nil ]
    when "series_jobs_made"
      jobs = Array(data["jobs"])
      [ "#{jobs.size == 1 ? "Booked 1 visit" : "Booked #{jobs.size} visits"}: #{jobs.map { |number, on| "#{number} (#{day.(on)})" }.join(", ")}", "calendar",
        [ ("Their “visit booked” emails and automations were held back: the client has the schedule." if data["held_back"]),
          ("#{Array(data["left_off"]).to_sentence} isn't on them: no longer on the team." if Array(data["left_off"]).any?) ].compact.join(" ").presence ]
    when "series_missed" then [ "Missed: #{Array(data["occurrences"]).map { |number, on| "visit #{number} (#{day.(on)})" }.join(", ")}. Its date passed before it could be booked.", "alert-triangle", nil ]
    when "series_schedule_emailed" then [ "“Your schedule” emailed to the client", "mail", nil ]
    when "series_schedule_not_emailed" then [ "No “Your schedule” email: #{data["reason"]}", "mail", nil ]
    when "occurrence_skipped" then [ "Visit #{data["occurrence"]} (#{day.(data["on"])}) skipped#{" and #{data["job"]} cancelled" if data["job"]}#{by}", "skip-forward", nil ]
    when "series_failed" then [ "Visits couldn't be booked: #{data["reason"]}", "alert-triangle", "We try again each night. The Visits card says when it works again." ]
    when "series_stopped" then [ "Visits stopped after #{day.(data["after"])}#{by}", "square", (("Cancelled #{Array(data["cancelled"]).to_sentence}." if Array(data["cancelled"]).any?)) ]
    end
    Entry.new(at: event.occurred_at, icon:, title:, detail:)
  end

  # QTE-08: why it went without the office: only those services, at their prices (and within the cap).
  def without_review(event, by)
    cap = " (within the #{event.data["cap"]} cap)" if event.data["cap"]
    detail = "Only services technicians can send without review, at their prices: #{Array(event.data["services"]).to_sentence}. Total #{event.data["total"]}#{cap}."
    Entry.new(at: event.occurred_at, icon: "zap", title: "Sent without review#{by}", detail:)
  end

  # The end of the valid-until day, if it passed while the client still hadn't answered.
  def expiry
    return [] unless quote.expired?

    [ Entry.new(at: quote.expires_on.in_time_zone(quote.business.time_zone).end_of_day, icon: "clock", title: "Expired without an answer") ]
  end

  def update_request
    return [] unless quote.update_requested_at

    [ Entry.new(at: quote.update_requested_at, icon: "clock", title: "The client asked for an updated quote") ]
  end

  # Client views, one entry per run of views between other events. Only the latest few hundred
  # are read: every page load is a view, and a history doesn't need them all.
  VIEWS_SHOWN = 500
  def grouped_views(others_at:)
    views = ClientLinkEvent.joins(:client_link).where(client_links: { linkable_type: "Quote", linkable_id: quote.id }, kind: "view")
                           .order(occurred_at: :desc).limit(VIEWS_SHOWN).pluck(:occurred_at).reverse
    views.chunk_while { |a, b| others_at.none? { _1 > a && _1 <= b } }.map do |run|
      Entry.new(at: run.last, icon: "eye", title: run.one? ? "Viewed by the client" : "Viewed #{run.size} times", since: (run.first if run.many?))
    end
  end
end
