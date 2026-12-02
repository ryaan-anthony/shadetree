# PAY-02 (#492, owner 2026-12-01): "How clients can pay", in the owner's words, on invoices.
class AddPaymentInstructionsToBusinesses < ActiveRecord::Migration[8.1]
  def change
    add_column :businesses, :payment_instructions, :text
  end
end
