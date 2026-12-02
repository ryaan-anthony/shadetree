# #581 (owner, 2026-12-02: freeze at send): a quote or invoice keeps the business's and client's
# details as they were when it went out: the business's name, contact details, address, logo and
# brand colour, the location it's from (CAT-07), and the client's name, company and property
# address. The client page, the emails about it and its PDF all read them (DocumentDetails), so
# they agree, and a later rename or edit only affects documents sent afterwards. Drafts read the
# live records. Each send of a revision (QTE-06, PAY-02) takes them again.
#
# Where the client's emails go isn't frozen: links and later emails use the client's current
# address. Documents sent before this existed have no snapshot and read the live records.
module SentDetails
  extend ActiveSupport::Concern

  included do
    before_save :capture_sent_details, if: :going_out?
  end

  # What the client sees: the snapshot once it went out, the live records for a draft (pass
  # live: false for a revision being prepared, whose client page still shows what was sent).
  def details(live: draft?) = DocumentDetails.new(self, live: live || sent_details.blank?)

  # What a stored PDF's names and letterhead depend on: the snapshot once there is one (later edits
  # don't change it), else the live client and property.
  def pdf_details_fingerprint
    return [ Zlib.crc32(JSON.generate(sent_details)) ] if sent_details.present?

    [ client.updated_at.to_f, property&.updated_at.to_f ]
  end

  private

  # Leaving draft: first sent, a revision sent, paid on the spot, or approved for the client.
  def going_out?
    return false if status == "draft"

    new_record? || (will_save_change_to_status? && status_in_database == "draft")
  end

  def capture_sent_details
    self.sent_details = DocumentDetails.capture(self)
    business.keep_sent_logo!
  end
end
