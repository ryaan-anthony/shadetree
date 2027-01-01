# JOB-04: "My day": the visits the signed-in member is going on, today first (in time order),
# then anything still open from earlier, then the next two weeks. Technicians land here.
# JOB-06: requests they're following up sit among them, at their time (or with the anytime
# ones); a done one stays until they create the quote or pass it back.
#
# MyDay places each on its own location's day (CAT-07).
class Admin::MyDayController < Admin::BaseController
  # OPS-03: what support may do while viewing as a member
  impersonation :allowed
  requires_permission :field_work

  def show
    day = MyDay.new(current_business, current_user)
    @today, @earlier, @upcoming = day.today, day.earlier, day.upcoming
    @texts_to_send = TextsToSend.new(current_business, membership: Current.membership).size # NTF-09
    # QTE-07: drafts they made from requests given to them, until they're sent.
    # JOB-11: my running timer, and my time on each visit listed (one query each).
    @running_timer = TimeEntry.running.where(user_id: current_user.id).includes(visit: { job: :client }).first
    ids = (@today + @earlier + @upcoming.values.flatten).grep(Visit).map(&:id)
    @tracked = TimeEntry.stopped.where(user_id: current_user.id, visit_id: ids).group(:visit_id).sum(Arel.sql("EXTRACT(EPOCH FROM stopped_at - started_at)"))
    @quote_drafts = (Quote.own_drafts_for(current_user).includes(:client).order(:created_at, :id).to_a if can?(:quote_requests) && !can?(:office))
  end
end
