# A billable event (BIL-02): a quote sent (QTE-04), a visit scheduled (JOB-02) or an invoice sent
# (PAY-02), each for one client. Plans meter the distinct clients served in a usage period (#615),
# so one client counts once however many of these they get. Recorded at most once per kind and
# subject, even under retries and concurrent requests.
class UsageEvent < ApplicationRecord
  include BusinessOwned

  KINDS = %w[quote_sent visit_scheduled invoice_sent].freeze

  belongs_to :subject, polymorphic: true
  belongs_to :client, optional: true

  validates :kind, inclusion: { in: KINDS }

  # True when this call recorded it; false when it was already there.
  def self.record!(kind, subject, client:, at: Time.current)
    raise ArgumentError, "unknown usage kind #{kind}" unless KINDS.include?(kind)

    result = insert({ business_id: subject.business_id, kind:, subject_type: subject.class.polymorphic_name, subject_id: subject.id,
                      client_id: client&.id, occurred_at: at, created_at: at, updated_at: at },
                    unique_by: %i[kind subject_type subject_id])
    result.rows.any?
  end
end
