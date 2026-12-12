# #653: the ways trades are paid on the spot (card on their own reader, Zelle, Venmo, Cash App)
# can be recorded. Existing keys stay as they are.
class AddTradePaymentMethods < ActiveRecord::Migration[8.1]
  BEFORE = %w[cash check bank_transfer other card].freeze
  AFTER = (BEFORE + %w[card_in_person zelle venmo cash_app]).freeze

  def up
    remove_check_constraint :payments, name: "payments_payment_method"
    add_check_constraint :payments, "payment_method IN (#{AFTER.map { "'#{_1}'" }.join(", ")})", name: "payments_payment_method"
  end

  def down
    execute "UPDATE payments SET payment_method = 'other' WHERE payment_method IN ('card_in_person', 'zelle', 'venmo', 'cash_app')"
    remove_check_constraint :payments, name: "payments_payment_method"
    add_check_constraint :payments, "payment_method IN (#{BEFORE.map { "'#{_1}'" }.join(", ")})", name: "payments_payment_method"
  end
end
