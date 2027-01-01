# NTF-09: one text waiting for someone at the business to send from their own phone: news of a client's visits
# (booked, moved, cancelled), tomorrow's reminder, or a late invoice. Or one they opened today, to open again.
# Found through TextsToSend. It says what to text; opening it records who and when, and it leaves the list.
class TextToSend
  VISITS_NAMED = 3
  INVOICE_AGAIN_AFTER = 7.days
  CHANGES = %w[scheduled changed cancelled].freeze

  attr_reader :kind, :visits, :invoice, :opened_at

  # kind: "scheduled", "changed", "cancelled" ("changed" for a mix), "reminder" or "invoice_late".
  def initialize(kind:, visits: [], invoice: nil, opened_at: nil)
    @kind, @visits, @invoice, @opened_at = kind, visits, invoice, opened_at
  end

  def id
    if invoice then "invoice-#{invoice.uid}"
    elsif kind == "reminder" then "visit-#{visits.first.uid}"
    else "client-#{client.uid}"
    end
  end

  def client = invoice ? invoice.client : visits.first.job.client
  def number = client.primary_phone.value
  def opened? = opened_at.present?

  # The words, before any link. `by`: who's sending it.
  def message(by:) = "#{self.class.greeting(client, by:)} #{news}"

  def self.greeting(client, by:)
    business, me = client.business, by.first_name.presence
    "#{[ "Hi", client.greeting_name.presence ].compact.join(" ")}, it's #{me || business.name}#{" from #{business.name}" if me}."
  end

  # The page the text links to, if there's one to open: the invoice, or the visit when it's just one.
  def linked = invoice || (visits.first if visits.one? && kind != "cancelled")

  # Records that `by` opened it, and takes it off the list. Opening it again only records that. Visits in one
  # text share its "batch", so it can be opened again as it was.
  def open!(by:)
    batch = SecureRandom.hex(4)
    settle!(told: true) do |record|
      record.is_a?(Invoice) ? record.record!(:text_opened, by:) : VisitEvent.record!(record, :text_opened, by:, text: kind, batch:)
    end
  end

  # Takes it off the list unsent. A late invoice comes back in a week, if it's still late.
  def skip!(by:) = settle!(told: false) { |record| record.record!(:text_skipped, by:) if record.is_a?(Invoice) }

  private

  def settle!(told:)
    Visit.transaction do
      (invoice ? [ invoice ] : visits).each do |record|
        settle_visit(record, told:) if record.is_a?(Visit) && !opened?
        yield record
      end
    end
  end

  # What the client knows now and, if they were told, when: news texted today isn't followed by a reminder (TextsToSend).
  def settle_visit(visit, told:)
    visit.update_columns(text_wanted_at: nil, texted: visit.client_state.merge({ "at" => (Time.current.iso8601 if told) }.compact),
                         reminder_sent_at: kind == "reminder" ? visit.reminder_sent_at || Time.current : visit.reminder_sent_at)
  end

  def news
    case kind
    when "invoice_late" then "Invoice #{invoice.number} for #{invoice.balance.format} was due #{invoice.due_on.strftime("%b %-d")}. Here it is:"
    when "reminder" then "A reminder of your visit tomorrow, #{time_of(visits.first)}."
    when "scheduled" then visits.one? ? "You're booked for #{listed}." : "You're booked for these visits: #{listed}."
    when "cancelled" then visits.one? ? "Your visit on #{listed} is cancelled." : "These visits are cancelled: #{listed}."
    else visits.one? ? "Your visit is now #{listed}." : "Your visits have changed: #{listed}."
    end
  end

  def listed
    named = visits.first(VISITS_NAMED).map { |visit| "#{time_of(visit)}#{" (cancelled)" if kind != "cancelled" && visit.status == "cancelled"}" }
    more = visits.size - named.size
    [ *named, ("and #{more} more" if more.positive?) ].compact.join("; ")
  end

  # "Tue, Jan 12, 8-10 am", "Tue, Jan 12 at 9 am", "Tue, Jan 12"; a plain hyphen, as texts are typed.
  def time_of(visit)
    day, time = visit.when_label.split(" · ", 2)
    case visit.timing
    when "window" then "#{day}, #{time.delete_prefix("Arrive ").tr("–", "-")}"
    when "exact" then "#{day} at #{time}"
    else day
    end
  end
end
