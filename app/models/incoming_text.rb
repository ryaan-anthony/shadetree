# NTF-06: a text the gateway received, by its webhook or read from its inbox, stored once. What
# happens to it:
#
# - command: STOP, START or HELP, done at once, whoever it's from;
# - received: from a number one business has been texting, so it's in that business's conversation with
#   the client it last texted there (NTF-08);
# - unclear: more than one business could be meant, one said it wasn't for them, or its client is gone,
#   so an operator looks. Neither is told of the other;
# - quarantined: junk until proven otherwise. A short code, a name, a number no business has
#   texted, or one the business blocked. No answer, no notice, deleted after 30 days, unless an operator gives it to a business.
#
# Not BusinessOwned: it has no business until we know whose it is, and only the console and NTF-08's
# own queries (by business) read it.
class IncomingText < ApplicationRecord
  self.filter_attributes += %i[number sender body body_digest]

  STATUSES = %w[received command unclear quarantined].freeze
  KEPT_FOR = 30.days
  MAX_LENGTH = 2000
  REPLY_WINDOW = 90.days  # a reply is to the business that last texted, this long
  UNCLEAR_WINDOW = 3.days # unless another did too, this recently
  SAME_WITHIN = 1.day     # the webhook's copy and the inbox's of one text
  NEAR = 10.minutes       # or their times are this close, however late the inbox is read
  WEBHOOK_LATE = 2.minutes # the webhook's copy, when the inbox was read first
  AUTO_REPLY_EVERY = 1.hour
  LOCK = 7_306_002
  REASONS = { "not_a_number" => "Not a phone number", "never_texted" => "No business has texted this number", "blocked" => "The business blocked this number",
              "no_client" => "The business has no client with this number now" }.freeze

  belongs_to :business, optional: true
  belongs_to :client, optional: true
  belongs_to :returned_by, class_name: "Business", optional: true # NTF-08: "Not for us"

  belongs_to :service_request, optional: true # NTF-08: the one it started

  validates :status, inclusion: { in: STATUSES }
  validate { errors.add(:client, "belongs to another business") if client_id && client&.business_id != business_id }

  before_validation { self.uid ||= SecureRandom.base58(BusinessOwned::UID_LENGTH) }

  scope :newest_first, -> { order(received_at: :desc, id: :desc) }
  scope :quarantined, -> { where(status: "quarantined") }
  scope :unclear, -> { where(status: "unclear") }
  scope :for_client, ->(client) { where(business_id: client.business_id, client_id: client.id, status: "received") } # by both: this table isn't scoped to a business
  scope :prunable, -> { quarantined.or(unclear.where(reason: "no_client")).where(created_at: ...KEPT_FOR.ago) }

  # The new record, or nil when we have this text already. gateway_key: from the inbox only.
  def self.receive(sender:, body:, gateway_key: nil, received_at: nil)
    sender = clean(sender).first(50)
    body = clean(body).first(MAX_LENGTH)
    return if sender.blank?

    received = TextMessage.across do
      transaction do
        connection.execute("SELECT pg_advisory_xact_lock(#{LOCK})")
        next if already_have?(sender, digest(body), gateway_key, received_at, stop: TextKeyword.of(body) == :stop)

        new(sender: TextNumber.normalize(sender) || sender, number: TextNumber.normalize(sender), body:, body_digest: digest(body), gateway_key:, webhook_seen: gateway_key.nil?,
            received_at: received_at&.clamp(KEPT_FOR.ago, Time.current) || Time.current).tap { _1.sort!(dated: gateway_key.nil? || received_at.present?) }
      end
    end
    received&.announce
    received
  end

  def to_param = uid
  def reason_label = REASONS[reason]

  # Decides what it is, saves it, and does what a command asks. dated: we know when it was sent; a START
  # that could be older than the STOP it follows doesn't undo it.
  def sort!(dated: true)
    command = number && TextKeyword.of(body)
    if command then self.status = "command"
    elsif number.nil? then assign_attributes(status: "quarantined", reason: "not_a_number")
    else route
    end
    save!
    add_to_conversation if status == "received"
    obey(command) if command && (dated || command != :start)
  end

  # An operator says whose it is. False when that business has no client with the number, or blocked it.
  def hand_over!(business)
    transaction do
      lock!
      next false unless status.in?(%w[unclear quarantined]) # another operator placed it

      give_to(business)
      next false unless status == "received"

      update!(handed_over_at: Time.current, reason: nil)
      add_to_conversation
      true
    end.tap { |given| given ? ActiveRecord.after_all_transactions_commit { announce } : reload }
  end

  # Tells the business. After it's stored, and never at its cost: a text isn't lost to a notice that failed.
  def announce
    return Observability.alert("texts.unclear", text: uid) if status == "unclear" # an operator places it
    return unless status == "received" && client_id

    Tenancy.with_business(business) { TextConversation.find_by(client:)&.announce(self) }
  rescue StandardError => error
    Rails.error.report(error, context: { incoming_text: uid })
  end

  class << self
    private

    def clean(value) = value.to_s.dup.force_encoding(Encoding::UTF_8).scrub("").delete("\u0000").strip

    # The two routes can differ in spacing and line ends, so those don't count.
    def digest(body) = OpenSSL::Digest::SHA256.hexdigest(body.gsub(/[[:space:]]+/, ""))

    # One text comes twice, in either order: by webhook, and from the inbox with a key. Each copy
    # is matched to one record only, so a client who writes "yes" twice is heard twice.
    def already_have?(sender, body_digest, gateway_key, received_at, stop:)
      return true if gateway_key && exists?(gateway_key:)

      same = where(sender: TextNumber.normalize(sender) || sender, body_digest:).order(:id)
      recent = same.where(created_at: SAME_WITHIN.ago..)
      near = same.where(received_at: (received_at - NEAR)..(received_at + NEAR)) if received_at
      # A second STOP does no harm, and one taken for a copy would be lost: only their times count for it.
      same = if near.nil? then recent
      elsif stop then near
      else recent.or(near)
      end
      twin = gateway_key ? same.find_by(gateway_key: nil) : same.find_by(webhook_seen: false, created_at: WEBHOOK_LATE.ago..)
      twin&.update!(gateway_key: gateway_key || twin.gateway_key, webhook_seen: true)
      twin.present?
    end
  end

  private

  def route
    latest = TextMessage.unscoped.went_out.from_a_business.where(number:).where(attempted_at: REPLY_WINDOW.ago..)
                        .group(:business_id).maximum(:attempted_at).sort_by { -_2.to_f }
    return assign_attributes(status: "quarantined", reason: "never_texted") if latest.empty?

    blocked = TextBlock.unscoped.where(number:).pluck(:business_id)
    latest = latest.reject { |id, _| id.in?(blocked) } # it's for one of the others, if there are any
    return assign_attributes(status: "quarantined", reason: "blocked") if latest.empty?
    return self.status = "unclear" if latest.count { _2 > UNCLEAR_WINDOW.ago } > 1

    give_to(Business.find(latest.first.first))
  end

  # Whose it is, and which of their clients it's from; for an operator to look at if there's none.
  def give_to(business)
    client = client_of(business) unless TextBlock.unscoped.exists?(business_id: business.id, number:)
    client ? assign_attributes(status: "received", business:, client:) : assign_attributes(status: "unclear", reason: "no_client")
  end

  # Whom the business last texted at the number, or else has with it. Every query names the business:
  # inside Tenancy.across_businesses nothing else keeps another's client out.
  def client_of(business)
    clients = Client.unscoped.where(business_id: business.id, erased_at: nil)
    last = TextMessage.unscoped.went_out.where(business_id: business.id, number:).where.not(client_id: nil).order(attempted_at: :desc).pick(:client_id)
    clients.find_by(id: last) ||
      clients.where(archived_at: nil, id: ClientContactMethod.unscoped.where(kind: "phone", normalized: number).select(:client_id)).order(last_activity_at: :desc).first
  end

  def add_to_conversation = Tenancy.with_business(business) { TextConversation.arrived!(self) }

  def obey(command)
    case command
    when :stop then answer("stop_confirmation") if TextOptOut.stop!(number, keyword: body.first(50), at: received_at)
    when :start then answer("start_confirmation") if TextOptOut.start!(number, at: received_at)
    when :help then answer("help")
    end
  end

  # Only someone a business has texted is answered, and nobody gets the same answer more than once an
  # hour, so another robot can't keep us talking. It's sent as the business that texted them last.
  def answer(kind)
    texts = TextMessage.unscoped.where(number:)
    return if texts.exists?(kind:, created_at: AUTO_REPLY_EVERY.ago..)

    business = texts.went_out.order(attempted_at: :desc).first&.business or return
    Tenancy.with_business(business) { TextMessage.queue!(to: number, kind:, body: TextAnswers.fetch(kind), priority: 0, expires_in: 1.hour) }
  end
end
