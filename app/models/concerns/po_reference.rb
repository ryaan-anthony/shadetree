# #656 (04-clients D2): the client's purchase order or reference number, optional, on quotes, jobs
# and invoices. Clients see it as "PO / reference" on quotes and invoices and their PDFs. A job
# made from a quote starts with the quote's; an invoice with its job's, else its quote's. After
# that each document keeps its own, so staff can change one (a new PO for the final bill) without
# touching the others.
module PoReference
  extend ActiveSupport::Concern

  MAX = 60

  included do
    normalizes :po_reference, with: ->(value) { value.to_s.squish.presence }
    validates :po_reference, length: { maximum: MAX }
  end
end
