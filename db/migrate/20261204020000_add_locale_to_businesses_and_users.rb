# PLT-24 (#604): languages. A business has one (English unless it was set up from the Spanish
# sign-up); a person has none until they choose one, and follows their business's until then.
# Adding a language widens both checks.
class AddLocaleToBusinessesAndUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :businesses, :locale, :string, null: false, default: "en"
    add_check_constraint :businesses, "locale IN ('en', 'es')", name: "businesses_locale_supported"
    add_column :users, :locale, :string
    add_check_constraint :users, "locale IS NULL OR locale IN ('en', 'es')", name: "users_locale_supported"
  end
end
