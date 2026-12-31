# NTF-08: a business's texts with one client, for the Messages list: when the last came, whether the
# office has read it, and whether it's done. The texts are TextMessage (out) and IncomingText (in).
#
# It starts when the client writes in or someone on the team does. Automatic texts alone don't start
# one, or every reminder would be in the list, but they show in it.
class TextConversation < ApplicationRecord
  include BusinessOwned

  self.filter_attributes += %i[number]

  NOTICE_EVERY = 1.hour # one notice while it stays unread, and another after this
  AUTO_REPLY_EVERY = 1.day
  AUTO_REPLY_WITHIN = 1.hour # of their text: one found late is answered by a person
  SENT_TWICE = 10.seconds
  IDLE_ACTIONS = %w[notify request reply].freeze # a client with no open work texts (Business#text_idle_action)
  IDLE_REPLY_LENGTH = 320
  DEFAULT_REPLY = "Thanks for your message! We'll get back to you by the next business day.".freeze
  READ = { unread_since: nil, notified_at: nil }.freeze
  VISIT_DAYS = 1 # a technician sees a client from the day before their visit to the day after

  belongs_to_business_record :client

  scope :open, -> { where(done_at: nil) }
  scope :done, -> { where.not(done_at: nil) }
  scope :unread, -> { where.not(unread_since: nil) }
  scope :in_order, -> { order(Arel.sql("text_conversations.unread_since IS NULL"), last_text_at: :desc, id: :desc) }

  class << self
    # Whether a business has Messages at all: while its plan has texts, and after, to read what was said.
    def shown?(business) = TextPolicy.available?(business) || exists?(business_id: business.id)

    # The clients whose texts a member may read: all for the office; for others, those of their own visits.
    def clients_for(membership)
      return Client.all if membership.can?(:office)
      return Client.none unless membership.can?(:field_work)

      today = membership.business.today
      visits = Visit.joins(:assignments).where(visit_assignments: { user_id: membership.user_id }, scheduled_on: (today - VISIT_DAYS)..(today + VISIT_DAYS))
      Client.where(id: Job.where(id: visits.where.not(status: "cancelled").select(:job_id)).select(:client_id))
    end

    # Someone on the team wrote to the client. The text is there whatever became of it. Send pressed
    # twice sends once.
    def write!(client, number:, body:, by:)
      client.with_lock("FOR NO KEY UPDATE") do # leaves room for the request or reply their own text may be starting
        next if TextMessage.where(client:, body:, sent_by: by, created_at: SENT_TWICE.ago..).where.not(status: "not_sent").exists?

        TextMessage.queue!(to: number, kind: TextKind::REPLY, body:, client:, by:, priority: TextMessage::URGENT).tap do |text|
          with(client, number).update!(number: text.number, last_text_at: Time.current, **READ)
        end
      end
    end

    # The client wrote in. Called as the text is stored; #announce does the rest once it is.
    def arrived!(text)
      conversation = lock_for(text) # not between someone reading it and marking it
      conversation.update!(number: text.number, last_text_at: [ conversation.last_text_at, text.received_at ].max,
                           unread_since: conversation.unread_since || Time.current, done_at: nil)
      ClientEvent.record!(text.client, :text_received, subject: text, at: text.received_at)
      conversation
    end

    # Clients by name or details, or by what was said. money: as TextThread, so a search can't find
    # what the thread leaves out.
    def search(query, money: true)
      like = "%#{sanitize_sql_like(query)}%"
      business_id = Current.business.id
      where(client_id: Client.search(query).select(:id))
        .or(where(client_id: IncomingText.where(business_id:).where("body ILIKE ?", like).select(:client_id)))
        .or(where(client_id: TextMessage.where.not(kind: money ? [] : TextKind::MONEY).where("body ILIKE ?", like).select(:client_id)))
    end

    private

    # Once more if it was deleted meanwhile (its last texts moved or sent back).
    def lock_for(text, again: true)
      with(text.client, text.number).lock!
    rescue ActiveRecord::RecordNotFound
      again ? lock_for(text, again: false) : raise
    end

    def with(client, number) = find_by(client:) || create_or_find_by!(client:) { _1.assign_attributes(business: client.business, number:, last_text_at: Time.current) }
  end

  def unread? = unread_since.present?
  def done? = done_at.present?
  def read! = with_lock { update!(**READ) if unread? }

  # The last text from the client to reach us (one may be found late): what someone has seen, when they say what to do with it.
  def newest = incoming.order(id: :desc).pick(:uid)

  # False, and nothing done, when the client has written since `seen`.
  def as_seen(seen)
    with_lock { newest == seen.presence && (yield || true) }
  end

  def done!(seen: newest) = as_seen(seen) { update!(done_at: Time.current, **READ) }

  def incoming = IncomingText.for_client(client)

  # The client's latest texts in a row, with nothing from us between: what "Not for us" and moving act on.
  def last_run
    latest = incoming.maximum(:received_at) or return IncomingText.none
    before = TextMessage.went_out.from_a_business.where(client:, attempted_at: ...latest).where.not(kind: TextKind::AUTO_REPLY).maximum(:attempted_at)
    before ? incoming.where(received_at: before..) : incoming
  end

  # The other clients with this number, whose text it could be.
  def others_with_number
    Client.active.where(id: ClientContactMethod.where(kind: "phone", normalized: number).select(:client_id)).where.not(id: client_id).alphabetical
  end

  # The text was for another business: it goes to the console, where an operator places it.
  def send_back!
    texts = give_up_run { |run| run.update_all(status: "unclear", business_id: nil, client_id: nil, returned_by_id: business_id, updated_at: Time.current) }
    texts.first&.announce
  end

  # Two clients share the number, and it was the other who wrote.
  def move_to!(other)
    give_up_run do |run|
      texts = run.to_a
      run.update_all(client_id: other.id, updated_at: Time.current)
      texts.each { self.class.arrived!(_1.reload) }
    end
  end

  def block!(by:)
    TextBlock.create_or_find_by!(business:, number:) { _1.blocked_by = by }
    done!
  end

  # A request from the client's last text, or the one they have open.
  def start_request!(by: nil)
    with_lock do
      open = client.service_requests.where(status: ServiceRequest::OPEN_STATUSES).recent.first and next open

      text = incoming.newest_first.first
      ServiceRequest.create!(client:, property: client.visit_property, source: "text", created_by: by, description: text&.body.presence || "Sent a text",
                             contact_name: client.display_name.first(120), contact_phone: number).tap { text&.update!(service_request: _1) }
    end
  end

  # Tells the team, and does what the business chose for a client with no open work.
  def announce(text)
    tell_team(text)
    with_lock do # two texts at once start one thing
      next if client.open_work?

      case business.text_idle_action
      when "request" then start_request! if business.requests_on?
      when "reply" then auto_reply if text.received_at.after?(AUTO_REPLY_WITHIN.ago)
      end
    end
  end

  private

  def tell_team(text)
    return if notified_at&.after?(NOTICE_EVERY.ago)

    update!(notified_at: Time.current)
    told = { business:, subject: client, title: "#{client.display_name} texted", body: text.body, path: Rails.application.routes.url_helpers.admin_conversation_path(client) }
    NotificationType.deliver("text_received", **told)
    going = Visit.joins(:job).where(jobs: { client_id: }, scheduled_on: business.today).where.not(status: "cancelled").includes(:assignees).flat_map(&:assignees).uniq
    office = business.business_users.active.select { _1.can?(:office) }.map(&:user_id) # told already
    going.reject! { _1.id.in?(office) }
    NotificationType.deliver("visit_text_received", to: going, **told) if going.any?
  end

  # Once a day at most, so another robot can't keep us talking.
  def auto_reply
    return unless business.owner&.can_send_to_clients? # ACC-01, as automations
    return if TextMessage.exists?(client:, kind: TextKind::AUTO_REPLY, created_at: AUTO_REPLY_EVERY.ago..)

    TextMessage.queue!(to: number, kind: TextKind::AUTO_REPLY, body: business.text_idle_reply, client:, priority: TextMessage::URGENT, expires_in: 1.hour)
  end

  # Takes the last run out of this conversation, with what was written about it.
  def give_up_run
    transaction do
      run = last_run
      ids = run.ids
      ClientEvent.where(client:, subject_type: "IncomingText", subject_id: ids).delete_all
      Notification.where(kind: %w[text_received visit_text_received], subject: client, created_at: (run.minimum(:created_at) || Time.current)..).delete_all
      drop_requests(ServiceRequest.where(client:, id: IncomingText.where(id: ids).select(:service_request_id)))
      yield IncomingText.where(id: ids).order(:received_at, :id)
      settle!
      IncomingText.where(id: ids).to_a
    end
  end

  # The requests those texts started go too, unless someone made or worked on them.
  def drop_requests(requests)
    requests.where(status: "new", created_by_id: nil).find_each do |request|
      next if request.quotes.any? || request.jobs.any? || request.notes.any? || request.follow_up

      ClientEvent.where(client:, subject: request).delete_all
      request.destroy!
    end
  end

  # After texts left it: gone if there's nothing more in it.
  def settle!
    last = [ incoming.maximum(:received_at), TextMessage.where(client:, kind: TextKind::REPLY).maximum(:created_at) ].compact.max
    last ? update!(last_text_at: last, **READ) : destroy!
  end
end
