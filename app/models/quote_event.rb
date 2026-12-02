# Staff actions on a quote that nothing else records (QTE-06), for its activity history:
# archived, unarchived, expiry_extended ({ "from", "to" }), duplicated ({ "from" => number }),
# revised ({ "revision" }), repriced ({ "location", "changed" }, CAT-08). Sends, views and client responses have their own records.
class QuoteEvent < ApplicationRecord
  include BusinessOwned
  include SupportAttribution # OPS-03

  KINDS = %w[archived unarchived expiry_extended duplicated revised repriced ready_for_review sent_without_review
             series_started series_jobs_made series_missed series_schedule_emailed series_schedule_not_emailed occurrence_skipped series_stopped series_failed
             change_order_sent change_order_applied change_order_withdrawn].freeze # ready_for_review: QTE-07; change_order_*: QTE-10 ({ "number" })
  # sent_without_review (QTE-08): { "services", "total", "cap" }, why it needed no review.
  # JOB-10, a recurring quote's series (its history): series_started ({ "summary" }); series_jobs_made
  # ({ "jobs" => [[number, date]], "held_back" => true: their "visit booked" emails and automations,
  # "left_off" => names no longer on the team }); series_missed ({ "occurrences" => [[n, date]] });
  # series_schedule_emailed ({ "to" }) or _not_emailed ({ "reason" }); occurrence_skipped
  # ({ "occurrence", "on", "job" }); series_stopped ({ "after", "cancelled" => job numbers }); series_failed ({ "reason" }).

  belongs_to_business_record :quote
  belongs_to :user, optional: true

  validates :kind, inclusion: { in: KINDS }

  def self.record!(quote, kind, by:, **data)
    create!(business: quote.business, quote:, kind: kind.to_s, user: by, data:, occurred_at: Time.current)
  end
end
