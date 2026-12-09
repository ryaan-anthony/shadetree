# ACC-10: Sign in with Google. An account links to at most one Google account (its stable "sub",
# never its email), and records whether it has a password the person chose: a Google-only account
# has a random one until they set their own.
class AddGoogleSignInToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :google_uid, :string
    add_column :users, :google_linked_at, :datetime
    add_column :users, :password_set, :boolean, null: false, default: true
    add_index :users, :google_uid, unique: true, where: "google_uid IS NOT NULL"
  end
end
