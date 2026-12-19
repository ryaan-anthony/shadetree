# What a line on a quote, a job (and later an invoice) shares: its fields, their limits, and
# how it prices (PLT-08). The including model says which document it belongs to with
# `document_currency`, and declares its own document and catalog_item associations.
module DocumentLine
  extend ActiveSupport::Concern

  MAX_UNIT_PRICE_CENTS = 10_000_000_000
  # #587: the quantity column keeps 4 decimals.
  MIN_QUANTITY = BigDecimal("0.0001")
  # #587 (owner, 2026-12-02): past these a builder line asks "Is $X right?" before it saves; the
  # hard limits above stay where they are.
  LARGE_PRICE = 1_000_000 # in the currency's major unit
  LARGE_QUANTITY = 100_000
  LONG_DESCRIPTION = 400 # characters; a line with a longer one may split across PDF pages

  included do
    include HasMoney
    include HasDiscount

    money :unit_price, currency: -> { document_currency }

    # A blank price is zero on every kind of line (the column can't be empty).
    alias_method :assign_unit_price, :unit_price=
    define_method(:unit_price=) { |value| assign_unit_price(value.nil? || (value.is_a?(String) && value.strip.empty?) ? "0" : value) }

    normalizes :name, with: ->(value) { value.to_s.squish }
    normalizes :description, with: ->(value) { value.to_s.strip.presence }
    normalizes :unit, with: ->(value) { value.to_s.squish.presence }

    validates :name, length: { maximum: 200 }
    validates :description, length: { maximum: 2_000 }
    validates :unit, length: { maximum: 20 }
    # Zero or more, under a million (#493: said plainly; the rule is unchanged).
    validates :quantity, numericality: true
    validate do
      next unless quantity && errors[:quantity].empty?

      errors.add(:quantity, :greater_than_or_equal_to, count: 0, message: "can't be negative") if quantity.negative?
      errors.add(:quantity, :less_than, count: 1_000_000, message: "is too large") if quantity >= 1_000_000
    end
    validate { errors.add(:unit_price, "is too large") if unit_price_cents.to_i.abs >= MAX_UNIT_PRICE_CENTS }
    # #587: what would be stored as 0 is refused, not saved as nothing.
    validate { errors.add(:quantity, :too_small, message: "is too small: use at least #{MIN_QUANTITY.to_s("F")}") if errors[:quantity].empty? && typed_quantity&.positive? && quantity.to_d.zero? }
    validate :large_values_confirmed, if: -> { @check_large }
    validate { @quantity_rounded = (typed = typed_quantity).present? && quantity.present? && typed != quantity.to_d && !quantity.to_d.zero? }
    validate { errors.add(:discount_amount, "can't be more than the line") if discount_kind == "amount" && discount_amount_cents.to_i > line_amount_cents }
  end

  def discount_currency = document_currency

  def to_pricing(rates)
    Pricing::Line.new(quantity: quantity.to_d, unit_price: unit_price || Money.zero(document_currency),
                      discount: pricing_discount, tax_rates: taxable ? rates : [])
  end

  def line_amount_cents = ((unit_price_cents || 0) * (quantity || 0)).round

  # The quantity box: what was typed when it couldn't be read, else the number without zeros.
  def quantity_for_form
    return quantity_before_type_cast.to_s if errors[:quantity].any?

    quantity.to_d.round(4).to_s("F").sub(/\.?0+\z/, "")
  end

  # #587: what was typed, as a number, when it was typed (nil once read back from the database).
  def typed_quantity
    raw = quantity_before_type_cast
    raw.is_a?(String) ? BigDecimal(raw.strip, exception: false) : nil
  end

  # #587: the typed quantity had more decimals than are kept, so it was rounded ("Rounded to 0.6667").
  # Noted when validated: once saved, the typed text is forgotten.
  def quantity_rounded? = @quantity_rounded || false

  # #587: a builder line with a price or quantity past LARGE_* asks before saving. `confirmed` is
  # the line's "Yes, that's right" box: the values it was ticked for (#large_values_key), so
  # changing them asks again.
  def check_large_values(confirmed)
    @check_large = true
    @large_confirmed = confirmed.to_s
  end

  def large_values_key = "#{unit_price_cents.to_i}|#{quantity.to_d.to_s("F")}"

  # "$2,000,000.00", "150,000", or "$2,000,000.00 × 150,000" when it has changed past the limits.
  def large_values_label
    price = unit_price if unit_price_cents && unit_price.amount.abs > LARGE_PRICE && (new_record? || will_save_change_to_unit_price_cents?)
    count = quantity.to_d if quantity && quantity.to_d > LARGE_QUANTITY && (new_record? || will_save_change_to_quantity?)
    [ price&.format, (ActiveSupport::NumberHelper.number_to_delimited(QuoteWork.number(count)) if count) ].compact.join(" × ").presence
  end

  def large_values_unconfirmed? = @large_unconfirmed.present?

  # Fills this line from one row of a builder form (BuiltDocument#sync_line_items).
  def assign_row(row, position:)
    check_large_values(row["confirm_large"]) if row.key?("confirm_large") # the builder's rows; copies aren't asked
    self.position = position
    self.catalog_item_id = catalog_item_id_for(row["catalog_item"].to_s) if row.key?("catalog_item")
    %w[name description unit].each { public_send("#{_1}=", row[_1]) if row.key?(_1) }
    self.quantity = row["quantity"].to_s.strip.presence || "0" if row.key?("quantity")
    self.unit_price = row["unit_price"].to_s.strip.presence || "0" if row.key?("unit_price")
    self.taxable = ActiveModel::Type::Boolean.new.cast(row["taxable"]) if row.key?("taxable")
    set_discount(row["discount_kind"], row["discount_value"]) if row.key?("discount_kind")
  end

  # The catalog's own units, said for a quantity other than one ("2 visits"). Typed units are
  # shown as typed: "6 cu yd" mustn't become "6 cu yds".
  PLURAL_UNITS = { "hour" => "hours", "visit" => "visits" }.freeze

  # "2.5 hours", "1 visit", "6 cu yd", or just "3" without a unit.
  def quantity_label = [ quantity_number, unit_for_quantity ].compact.join(" ")

  def quantity_number = quantity.to_d.round(4).to_s("F").sub(/\.?0+\z/, "")

  def unit_for_quantity
    return unit if unit.blank? || quantity.to_d == 1

    PLURAL_UNITS.fetch(unit, unit)
  end

  private

  def large_values_confirmed
    @large_unconfirmed = nil
    label = large_values_label or return
    return if @large_confirmed == large_values_key

    @large_unconfirmed = label
    errors.add(:base, :large_value, message: "Is #{label} right? Check “Yes, that's right” under the line to save it.")
  end

  # A catalog item by its uid, within the business (the default scope); unchanged lines whose
  # item is already loaded need no query.
  def catalog_item_id_for(uid)
    return if uid.empty?
    return catalog_item_id if association(:catalog_item).loaded? && catalog_item&.uid == uid

    CatalogItem.find_by(uid:)&.id
  end
end
