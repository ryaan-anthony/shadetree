# NTF-07: a client's yes to being texted: the number, when, how it was given and the words they (or
# whoever recorded it) saw. One is active per client, and its number is the one that's texted. It's
# kept once it ends, as the record that they had agreed.
#
# It ends when staff turn texts off, another of their numbers is chosen, or the number leaves the
# client. A STOP isn't here: that's the phone's own, for every business (TextOptOut).
class TextConsent < ApplicationRecord
  include BusinessOwned

  self.filter_attributes += %i[number]

  HOW = { "in_person" => "In person", "phone" => "On the phone", "written" => "In writing", "request_form" => "On your request form" }.freeze
  ASKED = HOW.except("request_form").freeze # what staff choose from
  STAFF_WORDING = "The client agreed to get texts about their work, and can reply STOP to end them.".freeze

  belongs_to_business_record :client
  belongs_to_business_record :service_request, optional: true
  belongs_to :recorded_by, class_name: "User", optional: true
  belongs_to :ended_by, class_name: "User", optional: true

  validates :source, inclusion: { in: %w[request_form staff] }
  validates :how, inclusion: { in: HOW.keys }, if: -> { source == "staff" }
  validates :number, format: { with: TextNumber::FORMAT }
  validates :wording, presence: true

  scope :active, -> { where(ended_at: nil) }

  # The words beside the request form's box, and what's kept with a yes.
  def self.form_wording(business)
    "#{business.name} can text me about this request and their work for me. Message and data rates may apply. Reply STOP to end texts."
  end

  # Records a yes for one of the client's own numbers, or returns nil when it isn't one. The same yes
  # again keeps the first record.
  def self.give!(client, number:, source:, wording:, how: nil, by: nil, service_request: nil, at: Time.current)
    number = TextNumber.normalize(number)
    client.with_lock do
      next if number.nil? || client.erased? || TextOptOut.stopped?(number) # only their START undoes a STOP
      next unless client.contact_methods.reload.any? { _1.phone? && _1.normalized == number }

      current = active.find_by(client:)
      next current if current&.number == number

      current&.end!("other_number", by:)
      create!(business: client.business, client:, number:, source:, how:, wording:, recorded_by: by, service_request:, given_at: at)
    end
  end

  # The number left the client: whoever has it now has to be asked.
  def self.number_gone!(client, number)
    transaction do
      Client.lock.where(id: client.id).pick(:id) # not while a yes is being recorded; never client.lock!, which drops what's still to save
      active.where(client:, number:).find_each { _1.end!("number_removed") }
    end
  end

  def end!(reason, by: nil) = update!(ended_at: Time.current, ended_reason: reason, ended_by: by)

  def given_label = HOW.fetch(source == "staff" ? how : source)
end
