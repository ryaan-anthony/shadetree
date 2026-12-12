# CAT-07: a document that belongs to one of the business's locations (requests, quotes, jobs,
# invoices; visits go by their job's). A new one starts where the document it came from is (a
# quote from a request, a job from a quote, an invoice from a job or quote), else at the
# signed-in member's default location, else the main location.
#
# #622: an inactive location (a smaller plan's) takes no new requests, quotes or jobs: creating one
# there is refused with a plain message. Invoices still can be (finishing work already there), and
# so can a job for a quote the client approved: the client agreed to that work.
module AtLocation
  extend ActiveSupport::Concern

  included do
    belongs_to_business_record :location
    before_validation(on: :create) { self.location ||= location_source&.location || default_location }
    validate(on: :update) { errors.add(:location, "is archived. Choose another.") if location_id_changed? && location&.archived? }
    validate(on: :update) { errors.add(:base, location.not_taking_work_message("moving work there")) if location_id_changed? && location&.inactive? }
    validate(on: :create) { errors.add(:base, location.not_taking_work_message(new_work_label)) if location&.inactive? && !continues_work_at_location? }
  end

  # The location's contact details for client pages, PDFs and emails, falling back to the
  # business's (the main location's are the business's anyway).
  def contact = location || business

  # QTE-04/PAY-02 (#519): whether a client could reach the business about it, by phone or email.
  # Sending a quote or invoice waits until it can.
  def contact_reachable? = contact.contact_phone.present? || contact.contact_email.present?

  # Who the client contacts: the business, and the location's name when it has several.
  def business_contact_name = [ business.name, contact.contact_label ].compact.join(" · ")

  private

  def location_source = nil

  # #622: whether a new one at an inactive location carries on work already there.
  def continues_work_at_location? = false

  def new_work_label = "a new #{self.class.model_name.human.downcase}"

  def default_location
    member = Current.membership if Current.membership&.business_id == business_id
    member ? member.document_location : business&.working_location
  end
end
