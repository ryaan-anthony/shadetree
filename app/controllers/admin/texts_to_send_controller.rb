# NTF-09: Texts to send: the texts waiting to go from the business's own phones. Opening one records it, then
# opens the phone's messages app filled in (as texting a quote does, SendingByText). Shadetree sends nothing.
class Admin::TextsToSendController < Admin::BaseController
  # OPS-03: what support may do while viewing as a member
  impersonation :allowed
  # CAT-07: as Home counts them. Technicians see their own, wherever they are.
  filters_by_location Visit, Invoice, only: :index, if: -> { can?(:office) }
  allow_any_member # those who work in the office, schedule or go on visits (require_texts)
  before_action :require_texts
  before_action :require_confirmed_sender, only: :create
  before_action :set_text, only: %i[create skip]

  def index
    @texts = texts
  end

  def create
    linked = @text.linked unless links_held? # #580: a visit's text goes without its link meanwhile
    body = @text.message(by: current_user)
    body = PhoneTextForm.new(message: linked.is_a?(Visit) ? "#{body} Details:" : body).body(helpers.client_link_url(linked.client_link!.token)) if linked
    @text.open!(by: current_user)
    redirect_to back_path, flash: { phone_text: { to: @text.number, body: } }
  end

  def skip
    @text.skip!(by: current_user)
    redirect_to back_path
  end

  private

  def require_texts
    deny!(:office, "no texts to send") unless %i[office schedule field_work].any? { can?(_1) }
  end

  def texts = TextsToSend.new(current_business, membership: Current.membership)

  # Handled meanwhile by a teammate, or no longer true (moved, paid): nothing to send.
  def set_text
    @text = texts.find(params[:id]) or redirect_to(back_path, notice: "That text isn't needed any more.")
  end

  # From a job's page, back to it.
  def back_path
    job = Job.find_by(uid: params[:job].to_s) if params[:job].present? && can?(:office)
    job ? admin_job_path(job) : admin_texts_to_send_path
  end
end
