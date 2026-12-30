# NTF-08: Messages. The office reads and answers every client's texts; someone who only does field
# work reads those of clients on their own visits. A conversation goes by its client's ID, so one can
# be opened before anything's been said.
class Admin::ConversationsController < Admin::BaseController
  impersonation :read_only, reads: %i[search] # OPS-03: support never writes to a client
  READING = %i[index show thread search].freeze
  PER_PAGE = 50

  allow_any_member only: READING # and #readers_only
  requires_permission :office
  leaves_session_alone only: %i[search thread]
  before_action { raise ActionController::RoutingError, "Not Found" unless TextConversation.shown?(current_business) }
  before_action :require_confirmed_sender, only: :write
  before_action :readers_only, only: READING
  before_action :set_client, except: %i[index search new create]
  before_action :set_conversation, only: %i[done reopen move send_back start_request block]

  def index = load_list

  # POST, so names and words stay out of URLs and logs.
  def search
    load_list
    render partial: "results", layout: false
  end

  def show
    @conversation = TextConversation.find_by(client: @client)
    @conversation&.read! if reading?
    load_list(done: @conversation&.done?)
    load_thread
  end

  # What's new since the page was opened: nothing, or the texts again.
  def thread
    @conversation = TextConversation.find_by(client: @client)
    @conversation&.read! if reading?
    load_thread
    return head(:no_content) if params[:seen] == @thread.version

    streams = [ turbo_stream.update("text-thread", partial: "thread", locals: { thread: @thread }) ]
    streams << turbo_stream.update("conversation-actions", partial: "actions", locals: { conversation: @conversation, client: @client }) if office? && @conversation
    render turbo_stream: streams
  end

  def new; end

  def create
    client = Client.active.find_by(uid: params[:client].to_s)
    client ? redirect_to(admin_conversation_path(client)) : redirect_to(new_admin_conversation_path, alert: "Choose a client to text.")
  end

  def write
    body = params[:body].to_s.strip
    return back(alert: "Write something to send.") if body.empty? || body == "#{current_business.name}:" # what the box starts with
    return back(alert: "That's too long for a text.") if body.length > TextMessage::MAX_LENGTH

    composer = TextComposer.new(@client, by: current_user)
    return back unless composer.ready? # the page says why

    TextConversation.write!(@client, number: composer.number, body:, by: current_user)
    back
  end

  def done
    return newer unless @conversation.done!(seen: params[:seen])

    redirect_to admin_conversations_path, notice: "Marked done. It comes back when #{@client.display_name} texts."
  end

  def reopen
    @conversation.update!(done_at: nil)
    back
  end

  def move
    other = @conversation.others_with_number.find_by(uid: params[:to].to_s)
    return back(alert: "Choose a client with the same number.") unless other

    return newer unless @conversation.as_seen(params[:seen]) { @conversation.move_to!(other) }

    redirect_to admin_conversation_path(other), notice: "Moved to #{other.display_name}."
  end

  def send_back
    return newer unless @conversation.as_seen(params[:seen]) { @conversation.send_back! }

    redirect_to admin_conversations_path, notice: "Sent to Shadetree to find who it's for."
  end

  def start_request
    return back(alert: "Requests are off in Settings.") unless current_business.requests_on?

    redirect_to admin_service_request_path(@conversation.start_request!(by: current_user)), notice: "Request started."
  end

  def block
    @conversation.block!(by: current_user)
    redirect_to admin_conversations_path, notice: "Blocked. Their texts won't reach you."
  end

  def unblock
    numbers = ClientTexting.new(@client).numbers.keys | [ TextConversation.where(client: @client).pick(:number) ].compact
    TextBlock.where(number: numbers).delete_all
    back(notice: "Unblocked.")
  end

  private

  # Whether opening it means the office has read it: not support, a technician or a link hovered over.
  def reading? = office? && !impersonation && request.headers["X-Sec-Purpose"] != "prefetch"

  helper_method def office? = can?(:office)

  def readers_only = (deny!(:field_work, "can't read texts") unless office? || can?(:field_work))

  def visible = @visible ||= TextConversation.clients_for(current_membership)

  def set_client = @client = visible.where(erased_at: nil).find_by_param!(params[:id])

  def set_conversation = @conversation = TextConversation.find_by!(client: @client)

  def load_thread = @thread = TextThread.new(@client, limit: params[:show], money: office?)

  def load_list(done: false)
    @query = params[:q].to_s.strip.first(100)
    @tab = params[:tab].presence_in(%w[open done]) || (done ? "done" : "open")
    all = TextConversation.where(client_id: visible.select(:id))
    all = all.search(@query, money: office?) if @query.present?
    @counts = { "open" => all.open.count, "done" => all.done.count }
    @page = params[:page].to_i.clamp(1, 1000)
    rows = all.public_send(@tab).in_order.includes(:client).limit(@page * PER_PAGE + 1).to_a
    @more = rows.size > @page * PER_PAGE
    @conversations = rows.first(@page * PER_PAGE)
    @snippets = TextSnippets.for(@conversations)
    @any = @counts.values.sum.positive? || (@query.present? && TextConversation.where(client_id: visible.select(:id)).exists?)
  end

  # They wrote again after the page was opened, so it's shown before anything's done with it.
  def newer = back(alert: "#{@client.display_name} just texted again. Have a look first.")

  def back(**flash) = redirect_to(params[:from] == "client" ? admin_client_path(@client, anchor: "client-conversation") : admin_conversation_path(@client), **flash)
end
