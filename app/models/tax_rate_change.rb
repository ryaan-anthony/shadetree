# #586: one edit of a tax rate's percent (CAT-04): from what, to what, who and when. Shown on the
# rate's edit page; only ever added.
class TaxRateChange < ApplicationRecord
  include BusinessOwned

  belongs_to :tax_rate
  belongs_to :changed_by, class_name: "User", optional: true

  scope :newest_first, -> { order(created_at: :desc, id: :desc) }

  def readonly? = persisted?
end
