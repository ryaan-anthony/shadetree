# #579: the operator console's list of businesses over their plan's team size (TeamLimit): seats
# used against the limit, days over, and drafts held (quotes that can't be sent until there's
# room). Live counts, worked out across businesses for operators only.
class Ops::TeamLimitReport
  Row = Data.define(:business, :used, :limit, :days_over, :held_drafts)

  SHOWN = 50

  def self.rows(today: Date.current)
    ids = TeamLimit.over_limit_business_ids
    return [] if ids.empty?

    Tenancy.across_businesses(reason: "operator console: businesses over their team limit (#579)") do
      # Held: drafts whose send would count as a new quote (never sent; revisions of sent quotes still go out).
      drafts = Quote.where(business_id: ids, status: "draft", archived_at: nil).where.not(id: QuoteSend.select(:quote_id)).group(:business_id).count
      Business.where(id: ids).includes(:plan).order(Arel.sql("team_over_limit_since NULLS LAST"), :id).limit(SHOWN).map do |business|
        entitlements = Entitlements.for(business)
        since = business.team_over_limit_since
        Row.new(business:, used: entitlements.used(:team_members), limit: entitlements.limit(:team_members),
                days_over: since ? (today - since.to_date).to_i : 0, held_drafts: drafts.fetch(business.id, 0))
      end
    end
  end
end
