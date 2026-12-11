# ADR 0033: the daily prune looks for finished imports whose file is due for purging.
class IndexClientImportsOnFinishedAt < ActiveRecord::Migration[8.1]
  def change
    add_index :client_imports, :finished_at, where: "finished_at IS NOT NULL"
  end
end
