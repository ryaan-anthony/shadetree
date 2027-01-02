# Sending a quote (QTE-04): by email (the branded email with a "View quote" button and the PDF
# attached), or by getting the link to send from the owner's own phone. The first send of
# either kind marks the quote sent and serves its client (plan usage, BIL-02, #615); resends don't.
class Admin::QuoteSendsController < Admin::BaseController
  # OPS-03: what support may do while viewing as a member
  impersonation :allowed
  include ConfirmedSender
  include ZeroTotalGuard
  include ClientAllowance
  include TestSendGuard
  include EmailPreviewing
  include SendingByText # NTF-09

  requires_permission :office
  include OwnQuoteAccess
  allow_any_member # QTE-07: also members who send the quotes they drafted (set_quote decides)
  # Emails per business per hour (one count with invoices' sends), and per quote per day (below): the platform's sending domain
  # isn't a relay. Only a quote's first send counts toward plan usage, so usage can't be the cap.
  rate_limit to: EmailMessage::CLIENT_EMAILS_PER_HOUR, within: 1.hour, by: -> { current_business.id }, only: :create, scope: "client-emails",
             with: -> { redirect_to new_admin_quote_send_path(@quote || params[:quote_id]), alert: "That's a lot of emails in an hour. Try again later." }
  EMAILS_PER_QUOTE_PER_DAY = 5

  before_action :set_quote
  before_action :refuse_sent_again, if: -> { without_review? && !@quote.draft? }, only: :create
  before_action :require_sendable
  before_action :require_named_lines
  before_action :require_without_review, if: -> { without_review? && @quote.draft? }
  before_action :require_confirmed_sender, only: :create
  before_action -> { refuse_test_send_elsewhere(@quote, :quote_send, new_admin_quote_send_path(@quote, from: ("setup" if from_setup?))) }, only: :create # #618
  before_action -> { require_reachable_business(@quote, new_admin_quote_send_path(@quote)) }, only: :create # #519
  before_action :require_quote_allowance, only: :create
  before_action :require_team_within_plan, only: :create # #579
  before_action :require_location_taking_work, only: :create # #622
  zero_total_guard :@quote, path: :new_admin_quote_send_path

  def new
    subject, message = usual_wording
    @form = QuoteSendForm.new(to: @quote.client.primary_email&.value, subject:, message:)
    @template_choices = template_choices
    @text = new_text_form if by_text?
    # The link itself is client-facing: only for accounts that may send (ACC-01).
    @link = @quote.active_client_link unless @quote.draft? || !current_user.can_send_to_clients? || links_held? # #580
  end

  def create
    # #580: while Shadetree checks a renamed business, a link can't be handed out; email is held instead.
    return refuse_links_during_review(new_admin_quote_send_path(@quote)) if params[:channel].in?(%w[link text]) && links_held?

    case params[:channel]
    when "link" then send_link
    when "text" then send_text
    else send_email
    end
  rescue ClientAllowance::LimitReached
    refuse_new_client(quote_limit_path)
  rescue TeamOverPlan
    redirect_to (without_review? ? edit_admin_quote_path(@quote) : new_admin_quote_send_path(@quote)), alert: TeamLimit.frozen_message(current_business)
  rescue NeedsReview => error
    redirect_to edit_admin_quote_path(@quote), alert: needs_review_message(error.message)
  rescue AlreadySent # a double submit: the first one sent it
    sent_by_them = @quote.reload.sent_by_id == current_user.id
    redirect_to (sent_by_them ? new_admin_quote_send_path(@quote) : admin_root_path), notice: "Quote #{@quote.number} was already sent."
  end

  private

  def mailer_for_preview = QuoteMailer
  def preview_params = { quote_id: @quote.id }
  def preview_document = @quote

  # BIL-03, #615: a quote's first send serves its client; at the plan's limit, a quote for a client
  # not yet served this period waits. Resends and revisions of quotes already sent never count.
  def require_quote_allowance
    return if !@quote.counts_toward_usage? || client_allowed?(@quote)

    refuse_new_client(quote_limit_path)
  end

  def quote_limit_path = without_review? ? edit_admin_quote_path(@quote) : new_admin_quote_send_path(@quote, from: ("setup" if from_setup?))

  class TeamOverPlan < StandardError; end

  # #579: while the team is over the plan's size, new quotes wait (resends of sent ones don't).
  def require_team_within_plan
    return if !@quote.counts_toward_usage? || !TeamLimit.frozen?(current_business)

    redirect_to (without_review? ? edit_admin_quote_path(@quote) : new_admin_quote_send_path(@quote)), alert: TeamLimit.frozen_message(current_business)
  end

  # #622: a new quote doesn't go out from a location a smaller plan made inactive (resends and
  # revisions of quotes already sent do: that work is under way). Moving it to the active location
  # lets it go.
  def require_location_taking_work
    return if !@quote.counts_toward_usage? || !@quote.location&.inactive?

    redirect_to (without_review? ? edit_admin_quote_path(@quote) : new_admin_quote_send_path(@quote)), alert: @quote.location.not_taking_work_message("a new quote")
  end

  # Re-checked inside the send's transaction with the business row locked, so two first sends
  # at the boundary can't both take the last allowance.
  def claim_quote_allowance!
    return unless @quote.counts_toward_usage?

    current_business.lock! # #579: the team check below takes the lock an accept or reactivation takes
    claim_client_allowance!(@quote)
    raise TeamOverPlan if Entitlements.for(current_business).over_team_limit?
  end

  def client_limit_message
    message = super
    return message unless without_review? # QTE-08: no grace send; theirs can still go to the office

    "#{message} Ask #{current_business.owner.first_name.presence || "the owner"} about a bigger plan, or mark it ready for review."
  end

  # QTE-08: a technician who doesn't send their own quotes sends a draft of theirs that's only
  # services they may send without review, at their prices. Checked here, and again inside the
  # send's transaction with the quote row locked, so a late autosave can't slip a change through.
  class NeedsReview < StandardError; end
  class AlreadySent < StandardError; end

  # Set by set_quote for these members, so their checks run whenever they're the one sending.
  def without_review? = @without_review_member == true

  # #590 (R3-50): the send page opened directly says why it can't send here, rather than
  # bouncing to the editor with a toast that's easy to miss.
  def require_without_review
    check = SendWithoutReview.new(@quote)
    return if check.qualifies?
    return redirect_to(edit_admin_quote_path(@quote), alert: needs_review_message(check.reason)) if request.post?

    @review_reason = check.reason
    render :needs_review, status: :forbidden
  end

  # #590 (R3-49): names the role first, so a member whose sending was turned off sees why.
  def needs_review_message(reason) = "#{ROLE_NEEDS_REVIEW} This one needs it (#{reason}). Mark it ready for review instead."
  ROLE_NEEDS_REVIEW = "Your role can't send quotes to clients without the office's review.".freeze
  helper_method def role_needs_review = ROLE_NEEDS_REVIEW

  # Inside the transaction: the quote as committed now, locked; returns what qualified it.
  def recheck_without_review!
    return unless without_review?

    fresh = Quote.lock.includes(:business, :client, :service_request, line_items: :catalog_item).find(@quote.id)
    raise AlreadySent unless fresh.draft?

    check = SendWithoutReview.new(fresh)
    raise NeedsReview, check.reason unless check.qualifies?

    @without_review_grounds = check.grounds
  end

  def record_without_review
    QuoteEvent.record!(@quote, :sent_without_review, by: current_user, **@without_review_grounds) if @without_review_grounds
  end

  # QTE-07: office staff send any quote; members with "Send their own quotes" only the ones they
  # drafted from requests (resends of them too); anyone else is refused.
  def set_quote
    scope = if !own_quotes_only? then Quote.all
    elsif can?(:send_own_quotes) && can?(:quote_requests) # never a revision the office started, nor a copy of an approved one
      Quote.where(created_by_id: current_user.id, revision: 1, status: %w[draft sent]).where.not(service_request_id: nil)
    elsif can?(:quote_requests) then without_review_scope # QTE-08
    else return deny!(:office, "can't send quotes")
    end
    @quote = scope.includes(:client, :line_items).find_by_param!(params[:quote_id])
  end

  # QTE-08: a member who quotes their requests but doesn't send their own sends only their drafts
  # that can go without review (checked before and inside the send). After a send by link, the
  # send page also opens for the quote they sent, to copy the link; sending it again is refused.
  def without_review_scope
    @without_review_member = true
    Quote.own_drafts_for(current_user).or(Quote.where(created_by_id: current_user.id, sent_by_id: current_user.id, revision: 1, status: "sent").where.not(service_request_id: nil))
  end

  def refuse_sent_again = redirect_to(new_admin_quote_send_path(@quote), notice: "Quote #{@quote.number} was already sent.")

  helper_method def link_only? = without_review? && !@quote.draft?

  # Where to go after (or instead of) sending: the quote's page for office staff; for members
  # sending their own, the draft while it's one, else their start page.
  helper_method def after_send_path(quote) = own_quotes_only? ? (quote.editable? ? edit_admin_quote_path(quote) : admin_root_path) : admin_quote_path(quote)

  def require_sendable
    return if @quote.sendable? || @quote.copy_sendable? # #289: a copy of an approved quote

    message = if @quote.client.erased? then "This client's details were erased, so nothing more can be sent to them."
    elsif @quote.line_items.empty? then "Add at least one line before sending."
    elsif @quote.past_expiry? then "Quote #{@quote.number} expired on #{l(@quote.expires_on)}. Change its valid-until date before sending."
    elsif @quote.needs_property? then "#{@quote.client.display_name} has more than one property. Choose the one this quote is for before sending."
    elsif (problem = @quote.schedule_problem) then "This quote repeats. #{problem}" # JOB-10
    else "Quote #{@quote.number} can't be sent now."
    end
    redirect_to(@quote.editable? ? edit_admin_quote_path(@quote, from: ("setup" if from_setup?)) : after_send_path(@quote), alert: message)
  end

  # #493: a draft's lines all have names before it goes out (a client would see a nameless row).
  def require_named_lines
    problem = @quote.editable? && @quote.unnamed_lines_problem or return
    redirect_to edit_admin_quote_path(@quote, from: ("setup" if from_setup?)), alert: problem, flash: { line_names: true } # #590: an autosave with every line named clears it
  end

  def send_link
    record_link_send(channel: "link")
    redirect_to new_admin_quote_send_path(@quote), notice: "Quote #{@quote.number} is marked as sent. Copy the link and send it from your phone."
  end

  # Marks it sent and returns the client's link, for staff to send themselves.
  def record_link_send(channel:, recipient: nil)
    link = Quote.transaction do
      claim_quote_allowance!
      recheck_without_review!
      @quote.mark_sent!(by: current_user, channel:, recipient:)
      record_without_review
      @quote.client_link!
    end
    track_first_quote
    link
  end

  def text_document = @quote
  def send_page(**) = new_admin_quote_send_path(@quote, **)
  def only_numbers_on_file? = own_quotes_only?

  def default_text
    about = " for #{@quote.title}" if @quote.title
    return "#{text_greeting} Here's a copy of the quote you approved#{about}:" if @quote.approved?

    "#{text_greeting} Here's your #{"updated " if @quote.revising?}quote#{about}:"
  end

  def send_email
    @form = QuoteSendForm.new(params.expect(quote_send: %i[to cc subject message]))
    valid = @form.valid? # (clears errors, so the daily limit is added after)
    only_on_file if valid && own_quotes_only?
    @form.errors.add(:base, "This quote has been emailed #{EMAILS_PER_QUOTE_PER_DAY} times today. Try again tomorrow.") if too_many_today?
    @template_choices = template_choices unless valid && @form.errors.empty?
    return render(:new, status: :unprocessable_content) unless valid && @form.errors.empty?

    # One transaction: the send, the usage event and the email record commit together, and the
    # email job is enqueued only after commit, so a quote is never "sent" without its email.
    Quote.transaction do
      claim_quote_allowance!
      recheck_without_review!
      quote_send = @quote.mark_sent!(by: current_user, channel: "email", recipient: @form.to, cc: @form.cc_header)
      record_without_review
      link = @quote.client_link!
      email = QuoteMailer.send_later(:sent, business: current_business, to: @form.to, kind: "quote_sent", related: @quote,
                                            quote_id: @quote.id, revision: @quote.revision, link_id: link.id, subject: @form.subject, message: @form.message, cc: @form.cc_header)
      quote_send.update!(email_message: email)
      @email = email
    end
    track_first_quote
    notice = email_sent_notice(@email, "Quote #{@quote.number}", @form.to)
    redirect_after_setup_step after_send_path(@quote), notice:
  end

  # QTE-07: someone sending their own quote sends to the client's addresses on file only.
  def only_on_file
    on_file = @quote.client.contact_methods.select(&:email?).map { _1.value.downcase }
    outside = [ @form.to, *@form.cc_list ].compact.reject { on_file.include?(_1.downcase) }
    @form.errors.add(:base, "Send it to the client's email on file. Ask the office to send it anywhere else.") if outside.any?
  end

  # MKT-04: the funnel's last step, when this send was the business's first.
  def track_first_quote
    Analytics.track("First Quote Sent", request:) if @quote.first_quote_sent?
  end

  def too_many_today? = @quote.sends.unscope(:order).where(channel: "email", created_at: 1.day.ago..).count >= EMAILS_PER_QUOTE_PER_DAY

  # NTF-03: the usual wording, then the business's own templates, filled in for this quote.
  def template_choices
    custom = MessageTemplate.custom.to_a
    return [] if custom.empty?

    values = MessageTemplate::Values.quote(@quote).merge(MessageTemplate::Values.sender(current_user, current_business))
    [ [ "Your usual wording", *usual_wording ] ] +
      custom.map { [ _1.name, MessageTemplate.render_subject(_1.subject, values), MessageTemplate.with_note(@quote.message, MessageTemplate.render(_1.body, values)) ] }
  end

  # NTF-03: the business's own wording for this email if it has some, else the standard; the
  # document's own message to the client above either (#488).
  def usual_wording
    subject, message = templated_wording unless @quote.approved? # a copy isn't asking for an answer (#289)
    [ subject || QuoteMailer.default_subject(@quote), MessageTemplate.with_note(@quote.message, message || default_message) ]
  end

  def templated_wording
    template = MessageTemplate.for_kind("quote_sent") or return
    values = MessageTemplate::Values.quote(@quote).merge(MessageTemplate::Values.sender(current_user, current_business))
    [ MessageTemplate.render_subject(template.subject, values), MessageTemplate.render(template.body, values) ]
  end

  def default_message
    name = @quote.client.display_name.split.first
    if @quote.approved? # #289: a copy of what they approved
      return "Hi #{name},\n\nHere's a copy of the quote you approved, for your records. You can see it any time with the button below, " \
             "and the PDF is attached.\n\nAny questions, just reply to this email.\n\n#{current_user.first_name.presence || current_business.name}"
    end
    if @quote.revising? # #582: a revision says it's an updated version
      return "Hi #{name},\n\nHere's an updated version of quote #{@quote.number}. It replaces the one we sent before. You can see the details " \
             "with the button below, and the PDF is attached.\n\nAny questions, just reply to this email.\n\n#{current_user.first_name.presence || current_business.name}"
    end
    "Hi #{name},\n\nThanks for the chance to quote this work. You can see all the details with the button below. " \
      "The PDF is attached too.\n\nAny questions, just reply to this email.\n\n#{current_user.first_name.presence || current_business.name}"
  end
end
