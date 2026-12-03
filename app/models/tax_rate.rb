# A named sales tax a business charges, e.g. "State 6.25%" (CAT-04). Rates marked
# applies_by_default form the set new documents apply to taxable lines; a document can
# change its own set, and a tax-exempt client starts with none.
#
# Documents never point at these rows: they copy #to_pricing (name and percent) when
# created, so editing or archiving a rate leaves existing quotes and invoices unchanged.
#
# #586 (owner, 2026-12-02): editing the percent keeps the same rate (its "Apply to new quotes and
# invoices" and locations still use it) and records the change (TaxRateChange). A draft holding the
# old percent is offered the new one in its builder (.offer), never changed silently.
class TaxRate < ApplicationRecord
  include BusinessOwned

  MAX_ACTIVE = 10

  has_many :percent_changes, -> { newest_first }, class_name: "TaxRateChange", dependent: :delete_all

  # Who is editing the rate, for its history.
  attr_accessor :changed_by
  after_update :record_percent_change, if: :saved_change_to_percent?

  normalizes :name, with: ->(name) { name.to_s.squish }

  validates :name, presence: true, length: { maximum: 40 }
  validates :percent, presence: true, numericality: { greater_than: 0, less_than_or_equal_to: 100 }
  validate :percent_has_at_most_four_decimals
  validate :name_unique_among_active, if: -> { archived_at.nil? && (new_record? || will_save_change_to_name? || will_save_change_to_archived_at?) }
  validate :within_active_limit, if: -> { archived_at.nil? && (new_record? || will_save_change_to_archived_at?) }

  # The name and limit checks read other rows, so saves of an active rate take a lock on the
  # business row first (validation runs inside the save transaction): two submits at once
  # can't both pass. The unique index is the backstop for anything that still collides.
  before_validation :lock_business, if: -> { archived_at.nil? && business_id }

  scope :active, -> { where(archived_at: nil) }
  scope :archived, -> { where.not(archived_at: nil) }
  scope :ordered, -> { order(:position, :id) }
  scope :default_set, -> { active.where(applies_by_default: true).ordered }

  before_create { self.position = (self.class.maximum(:position) || -1) + 1 }

  # The rates a new document applies to its taxable lines.
  def self.for_new_document(client: nil, location: nil)
    return [] if client&.tax_exempt

    (location ? location.default_tax_rates : default_set).map(&:to_pricing)
  end

  # #586: what a draft's builder offers, from the rates it holds (`held`, its Pricing::TaxRates):
  # the business's active rates in order, each replaced by the draft's own copy of the same name (so
  # a name is never offered twice), then held rates no active one is named like (an archived rate
  # can stay). `updates` pairs a held copy with the active rate when their percents differ.
  Offer = Data.define(:rates, :updates)

  def self.offer(held)
    held = held.to_a
    current = active.ordered.map(&:to_pricing)
    same = ->(a, b) { a.name.casecmp?(b.name) }
    rates = current.map { |rate| held.find { same.(_1, rate) } || rate } + held.reject { |rate| current.any? { same.(_1, rate) } }
    updates = held.filter_map { |rate| (now = current.find { same.(_1, rate) }) && now.percent != rate.percent ? [ rate, now ] : nil }
    Offer.new(rates: rates.uniq, updates:)
  end

  # #586: one rate per name: of two of one name, the business's current one, else the first.
  def self.one_per_name(rates)
    current = nil
    rates.group_by { _1.name.downcase }.values.map do |same|
      next same.first if same.one?

      current ||= active.map(&:to_pricing)
      same.find { |rate| current.any? { _1.name.casecmp?(rate.name) && _1.percent == rate.percent } } || same.first
    end
  end

  # #586: the percent the name says ("County 1%"), when it isn't the rate's.
  def name_percent_mismatch
    said = name.to_s[/(\d+(?:\.\d+)?)\s*%/, 1] or return
    said if percent && BigDecimal(said) != percent.to_d
  end

  def archived? = archived_at.present?
  def archive! = update!(archived_at: Time.current)
  def restore! = update!(archived_at: nil)

  def to_pricing = Pricing::TaxRate.new(name:, percent:)

  # "6.25%": trailing zeros dropped, never scientific notation.
  def percent_label
    return "" if percent.nil?

    "#{percent.to_d.round(4).to_s("F").sub(/\.?0+\z/, "")}%"
  end

  def label = "#{name} #{percent_label}"

  private

  def lock_business = Business.where(id: business_id).lock.pluck(:id)

  def record_percent_change
    from, to = saved_change_to_percent
    percent_changes.create!(from_percent: from, to_percent: to, changed_by:)
  end

  def create_or_update(...)
    super
  rescue ActiveRecord::RecordNotUnique
    errors.add(:name, "is already used by another tax rate")
    false
  end

  def percent_has_at_most_four_decimals
    # The column keeps 4 decimals and would silently round more, so reject them as typed.
    raw = percent_before_type_cast
    return unless raw.is_a?(String) && raw.strip.match?(/\A\d*\.\d{5,}\z/)

    errors.add(:percent, "can have at most 4 decimal places")
  end

  def name_unique_among_active
    taken = self.class.active.where("lower(name) = ?", name.to_s.downcase).where.not(id:).exists?
    errors.add(:name, "is already used by another tax rate") if taken
  end

  def within_active_limit
    errors.add(:base, "You can have up to #{MAX_ACTIVE} tax rates. Archive one you no longer use.") if self.class.active.where.not(id:).count >= MAX_ACTIVE
  end
end
