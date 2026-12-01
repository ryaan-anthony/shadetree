# CLI-02 (#494): the search digest is now stored without accents, so existing clients are
# rebuilt here and found by "nunez" without being re-saved (erased ones keep their empty
# digest). In batches, as the first backfill; safe to re-run.
class FoldAccentsInClientSearch < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  BATCH = 1_000

  def up
    max = select_value("SELECT max(id) FROM clients").to_i
    (0..max).step(BATCH) do |from|
      execute "UPDATE clients SET search_text = #{Client::SEARCH_TEXT_SQL} WHERE erased_at IS NULL AND id > #{from} AND id <= #{from + BATCH}"
    end
  end

  def down; end
end
