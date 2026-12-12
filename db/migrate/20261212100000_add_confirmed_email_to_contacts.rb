# #673 (D3): the business email (and a location's) reaches clients only once confirmed by link.
# The confirmed address is kept, so a changed email needs confirming again and changing back
# doesn't.
class AddConfirmedEmailToContacts < ActiveRecord::Migration[8.1]
  def change
    add_column :businesses, :confirmed_email, :string
    add_column :locations, :confirmed_email, :string
  end
end
