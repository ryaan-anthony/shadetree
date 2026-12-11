# #614: the funnel for businesses created in a period (Ops::FunnelReport). Counts only: no
# business is named, so viewing it isn't written to the audit log (opening a business is).
class Ops::FunnelController < Ops::BaseController
  def show
    @report = Ops::FunnelReport.new(params)
  end
end
