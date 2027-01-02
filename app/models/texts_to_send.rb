# NTF-09: the texts waiting to be sent from the business's own phones, for clients with a phone and no email:
# what an email would have told them. Worked out from the visits and invoices as they are now, so a visit moved
# or an invoice paid meanwhile is right, or gone. The office sees all of them; anyone else only those about
# visits they're going on, and never invoices.
#
#   texts = TextsToSend.new(business, membership: Current.membership)
#   texts.visit_changes, .reminders, .late_invoices   # waiting, as TextToSend
#   texts.opened_today                                # to open again
#   texts.find("visit-abc123")
class TextsToSend
  def initialize(business, membership: nil)
    @business = business
    @membership = membership
  end

  def waiting = visit_changes + reminders + late_invoices
  delegate :size, :any?, :empty?, to: :waiting

  # One text per client, of their visits booked, moved or cancelled since they were last told (Visit#tell_client).
  # Still theirs to hear if an email was added since: that email won't say it.
  def visit_changes
    @visit_changes ||= begin
      changed = visits.where.not(text_wanted_at: nil).where(scheduled_on: (@business.today - 1)..).in_order.select do |visit|
        !visit.too_late_to_text? && (kind = visit.text_change_kind) && @business.client_visit_email?(kind) && visit.job.client.textable?
      end
      changed.group_by { _1.job.client_id }.values.map do |together|
        kinds = together.map(&:text_change_kind).uniq
        TextToSend.new(kind: kinds.one? ? kinds.first : "changed", visits: together)
      end
    end
  end

  # Tomorrow's visits, on each one's own clock, all day today. One waiting above, or texted about today, is enough.
  def reminders
    @reminders ||= if @business.client_visit_email?("reminder")
      pending = visit_changes.flat_map(&:visits).to_set(&:id)
      visits.where(status: "scheduled", reminder_sent_at: nil, scheduled_on: @business.today..(@business.today + 2)).in_order.select do |visit|
        visit.scheduled_on == visit.time_zone.today + 1 && !pending.include?(visit.id) && !texted_today?(visit) && visit.job.client.texted_not_emailed?
      end.map { TextToSend.new(kind: "reminder", visits: [ _1 ]) }
    else
      []
    end
  end

  # Past due, and not texted about or skipped in the last week. None while links can't be handed out (#580).
  def late_invoices
    @late_invoices ||= if office? && !@business.send_review_pending?
      late = Invoice.overdue(@business.today).includes(:business, client: :contact_methods).order(:due_on, :id).select { _1.client.texted_not_emailed? }
      recent = InvoiceEvent.where(invoice_id: late.map(&:id), kind: %w[text_opened text_skipped], occurred_at: TextToSend::INVOICE_AGAIN_AFTER.ago..).pluck(:invoice_id).to_set
      late.reject { recent.include?(_1.id) }.map { TextToSend.new(kind: "invoice_late", invoice: _1) }
    else
      []
    end
  end

  # Since midnight, newest first, while what each says still holds: one about a visit that has changed since is gone.
  def opened_today
    @opened_today ||= begin
      since = @business.time_zone.now.beginning_of_day
      events = VisitEvent.where(kind: "text_opened", occurred_at: since.., visit_id: visits.select(:id)).includes(visit: VISIT_RECORDS).order(occurred_at: :desc, id: :desc).to_a
      texts = events.group_by { _1.data["batch"] }.values.filter_map do |together|
        kind, seen = together.first.data["text"], together.map(&:visit)
        next unless seen.all? { still_true?(kind, _1) }

        TextToSend.new(kind:, visits: seen.sort_by { [ _1.scheduled_on, _1.id ] }, opened_at: together.first.occurred_at)
      end
      (texts + invoices_opened(since)).sort_by(&:opened_at).reverse.uniq(&:id)
    end
  end

  def find(id) = (waiting + opened_today).find { _1.id == id.to_s }

  # For the job's own page, right after its visits changed.
  def for_job(job) = visit_changes.find { |text| text.visits.any? { _1.job_id == job.id } }

  private

  VISIT_RECORDS = [ :business, { job: [ :location, { client: :contact_methods } ] } ].freeze
  private_constant :VISIT_RECORDS

  def office? = @membership.nil? || @membership.can?(:office)

  def visits
    return Visit.includes(VISIT_RECORDS) if office? || @membership.can?(:schedule)

    Visit.where(id: VisitAssignment.where(user_id: @membership.user_id).select(:visit_id)).includes(VISIT_RECORDS)
  end

  def invoices_opened(since)
    return [] unless office? && !@business.send_review_pending?

    InvoiceEvent.where(kind: "text_opened", occurred_at: since..).includes(invoice: [ :business, { client: :contact_methods } ]).order(occurred_at: :desc, id: :desc)
                .uniq(&:invoice_id).select { Invoice::OUTSTANDING.include?(_1.invoice.status) && _1.invoice.client.texted_not_emailed? }
                .map { TextToSend.new(kind: "invoice_late", invoice: _1.invoice, opened_at: _1.occurred_at) }
  end

  # They know the visit as it is now, and a reminder is still of tomorrow.
  def still_true?(kind, visit)
    visit.job.client.textable? && !visit.too_late_to_text? && visit.text_change_kind.nil? && visit.texted.present? &&
      (kind == "reminder" ? visit.status == "scheduled" && visit.scheduled_on == visit.time_zone.today + 1 : true)
  end

  def texted_today?(visit)
    at = visit.texted&.dig("at") or return false
    Time.iso8601(at).in_time_zone(visit.time_zone).to_date == visit.time_zone.today
  end
end
