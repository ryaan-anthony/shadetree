# The console's home (OPS-01): where to go next. OPS-02 adds the business directory.
class Ops::DashboardController < Ops::BaseController
  def index
    @recent = AuditEntry.newest_first.includes(:business, :target_user).limit(10)
    @append_only = AuditEntry.append_only?
    @open_messages = ContactMessage.not_spam.unhandled.count # MKT-02
    @job_health = JobHealth.current # PLT-10
    @text_status = Ops::TextStatus.new # NTF-06
    @email_events = EmailEventTally.recent(days: 7) # NTF-05
    @over_team_limit = Ops::TeamLimitReport.rows # #579
  end
end
