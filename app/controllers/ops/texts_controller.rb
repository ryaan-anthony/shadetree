# NTF-06: text messages in the console: is the gateway working, the switch and the limits, and the
# incoming texts nobody but an operator can place. Numbers and texts show here only; opening a tab
# and handing a text over are audited without them.
class Ops::TextsController < Ops::BaseController
  TABS = { "quarantined" => "Quarantine", "unclear" => "Whose is it?" }.freeze
  LIMITS = { "texts_per_minute" => 1..30, "texts_per_day" => 1..5000 }.freeze
  SHOWN = 100

  before_action :require_recent_verification, except: :index

  def index
    @tab = TABS.key?(params[:tab]) ? params[:tab] : (IncomingText.unclear.exists? ? "unclear" : "quarantined")
    @counts = TABS.keys.index_with { IncomingText.where(status: _1).count }
    @texts = IncomingText.where(status: @tab).newest_first.includes(:returned_by).limit(SHOWN).to_a
    @status = Ops::TextStatus.new
    @candidates = @tab == "unclear" ? @status.candidates_for(@texts) : {}
    audit!("texts.viewed", tab: @tab) if @texts.any?
  end

  # Hands a text to a business.
  def update
    text = IncomingText.where(status: TABS.keys).find_by!(uid: params[:id].to_s)
    business = Business.find_by(uid: params[:business].to_s.strip)
    return redirect_to(ops_texts_path(tab: text.status), alert: "There's no business with that ID.") unless business

    tab = text.status
    given = IncomingText.transaction { text.hand_over!(business).tap { audit!("texts.handed_over", business:, text: text.uid) if _1 } }
    return redirect_to(ops_texts_path(tab:), alert: "It wasn't given: #{business.name} has no client with that number, or blocked it, or someone just placed it.") unless given

    redirect_to ops_texts_path(tab:), notice: "Given to #{business.name}."
  end

  # Texts as a whole, on or off, for this app.
  def switch
    on = params[:on] == "1"
    PlatformSetting.transaction do
      PlatformSetting.set!("text_messages", on ? "on" : "off")
      audit!("texts.switched", on:)
    end
    TextGatewayHealth.clear_all # what failed before says nothing about now
    SendTextsJob.soon
    redirect_to ops_texts_path, notice: on ? "Text messages are on." : "Text messages are off."
  end

  # The pause for everyone, or the limits.
  def settings
    changes = if params.key?(:paused) then { "texts_paused" => params[:paused] == "1" }
    else LIMITS.to_h { |key, range| [ key, params[key].to_s[/\A\d{1,5}\z/].to_i.then { range.cover?(_1) ? _1 : nil } ] }
    end
    return redirect_to(ops_texts_path, alert: "Send 1 to 30 a minute, and 1 to 5000 a day.") if changes.value?(nil)

    PlatformSetting.transaction do
      changes.each { |key, value| PlatformSetting.set!(key, value) }
      audit!("texts.settings_changed", **changes.symbolize_keys)
    end
    SendTextsJob.soon
    redirect_to ops_texts_path, notice: changes["texts_paused"].nil? ? "Limits saved." : (changes["texts_paused"] ? "Sending is paused." : "Sending again.")
  end

  # The switch for one business, on its page.
  def business
    business = Business.find_by!(uid: params[:business_id].to_s)
    off = params[:paused] == "1"
    Business.transaction do
      business.update!(texts_paused_at: off ? Time.current : nil)
      audit!("texts.business_switched", business:, off:)
    end
    redirect_to ops_business_path(business, anchor: "texts"), notice: off ? "#{business.name} can't send texts." : "#{business.name} can send texts again."
  end
end
