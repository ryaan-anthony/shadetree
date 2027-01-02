# NTF-09: a quote or invoice can go as a text from the business's own phone, and a client can be one nobody texts.
class AddPhoneTexts < ActiveRecord::Migration[8.1]
  def change
    add_column :clients, :no_texts, :boolean, null: false, default: false
    %i[quote_sends invoice_sends].each do |table|
      remove_check_constraint table, "channel IN ('email', 'link')", name: "#{table}_channel"
      add_check_constraint table, "channel IN ('email', 'link', 'text')", name: "#{table}_channel"
    end
  end
end
