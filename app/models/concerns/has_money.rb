# Money columns on Active Record models: an integer `<name>_cents` column, with the currency
# taken from the record (usually its business).
#
#   class LineItem < ApplicationRecord
#     include HasMoney
#     money :unit_price, currency: -> { quote.business.currency }
#   end
#
#   item.unit_price = "12.50"   # stores unit_price_cents = 1250
#   item.unit_price             # => #<Money 12.50 USD>
#
# Blank input stores nil. Unparseable input stores nil and adds a validation error, so
# forms can show "Unit price is not a valid amount" instead of saving zero. #587: a decimal comma
# ("12,50") says how to type it, and an amount past what the column holds is "too large", not a 500.
module HasMoney
  extend ActiveSupport::Concern

  # The columns are bigint; anything near that is a typo, refused before the database would.
  MAX_CENTS = 10**15

  class_methods do
    def money(name, currency: -> { business.currency })
      column = "#{name}_cents"
      invalid = "@_#{name}_invalid_input"
      problem = "@_#{name}_problem" # :decimal_comma, :too_large or nil (not an amount)

      define_method(name) do
        cents = self[column]
        cents.nil? ? nil : Money.new(cents, instance_exec(&currency))
      end

      define_method("#{name}=") do |value|
        instance_variable_set(invalid, nil)
        instance_variable_set(problem, nil)
        self[column] =
          case value
          when nil, "" then nil
          when Money
            expected = instance_exec(&currency)
            raise Money::CurrencyMismatch, "#{name} is #{expected}, got #{value.currency}" unless value.currency == expected

            value.cents
          else
            Money.parse(value, instance_exec(&currency)).cents.tap { raise RangeError if _1.abs >= MAX_CENTS }
          end
      rescue ArgumentError, RangeError => error
        raise if error.is_a?(Money::CurrencyMismatch)

        instance_variable_set(invalid, value)
        instance_variable_set(problem, :decimal_comma) if error.is_a?(Money::DecimalComma)
        instance_variable_set(problem, :too_large) if error.is_a?(RangeError)
        self[column] = nil
      end

      # Keeps what the user typed in the form when it couldn't be parsed.
      define_method("#{name}_before_type_cast") do
        instance_variable_get(invalid) || public_send(name)&.to_s
      end

      validate do
        next unless instance_variable_get(invalid)

        case instance_variable_get(problem)
        when :decimal_comma then errors.add(name, :decimal_comma, message: "has a decimal comma. #{Money::DECIMAL_COMMA_MESSAGE}")
        when :too_large then errors.add(name, :too_large, message: "is too large")
        else errors.add(name, :not_a_money_amount, message: "is not a valid amount")
        end
      end
    end
  end
end
