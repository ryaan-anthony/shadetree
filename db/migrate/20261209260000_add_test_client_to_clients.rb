# #618: "Try it on yourself". A test client is the member who tried it (their name and sign-in
# email), so they get the quote or invoice and answer it as a client would. Lists label it "Test",
# and it archives with its quotes in one click. False for every client today.
class AddTestClientToClients < ActiveRecord::Migration[8.1]
  def change
    add_column :clients, :test_client, :boolean, default: false, null: false
    add_index :clients, :business_id, where: "test_client", name: "index_clients_on_business_id_test"
  end
end
