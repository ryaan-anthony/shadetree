# Launch spec 4.1: an append-only record of each acceptance of the Terms and Privacy Policy (which
# versions, when, from where and how), beside the latest versions kept on users.
class CreateLegalAcceptances < ActiveRecord::Migration[8.1]
  def change
    create_table :legal_acceptances do |t|
      t.references :user, null: false, foreign_key: { on_delete: :cascade }
      t.string :terms_version, null: false
      t.string :privacy_version, null: false
      t.datetime :accepted_at, null: false
      t.string :ip_address
      t.string :user_agent, limit: 500
      t.string :via, null: false
      t.datetime :created_at, null: false
    end
    add_check_constraint :legal_acceptances, "via IN ('signup_form', 'google_signup', 'invite', 'reacceptance')", name: "legal_acceptances_via"
  end
end
