# CLI-02 (#494): the search digest is now stored without accents, so existing clients are
# rebuilt here and found by "nunez" without being re-saved (erased ones keep their empty
# digest). In batches, as the first backfill; safe to re-run. The SQL is written out, as it was
# when this ran (Client::SEARCH_TEXT_SQL at the time), so later changes to the app don't change
# it. After the deploy, run bin/rails clients:reindex_search for clients the old release saved
# meanwhile (docs/runbooks/operations.md, Deploy).
class FoldAccentsInClientSearch < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  BATCH = 1_000

  FROM = "ÀÁÂÃÄÅÇÈÉÊËÌÍÎÏÑÒÓÔÕÖÙÚÛÜÝàáâãäåçèéêëìíîïñòóôõöùúûüýÿĀāĂăĄąĆćĈĉĊċČčĎďĒēĔĕĖėĘęĚěĜĝĞğĠġĢģĤĥĨĩĪīĬĭĮįİĴĵĶķĹĺĻļĽľŃńŅņŇňŌōŎŏŐőŔŕŖŗŘřŚśŜŝŞşŠšŢţŤťŨũŪūŬŭŮůŰűŲųŴŵŶŷŸŹźŻżŽžȘșȚțØøĐđŁłı"
  TO = "aaaaaaceeeeiiiinooooouuuuyaaaaaaceeeeiiiinooooouuuuyyaaaaaaccccccccddeeeeeeeeeegggggggghhiiiiiiiiijjkkllllllnnnnnnoooooorrrrrrssssssssttttuuuuuuuuuuuuwwyyyzzzzzzssttooddlli"

  SEARCH_TEXT = <<~SQL.squish
    replace(replace(replace(replace(replace(replace(lower(translate(normalize(
      concat_ws(' ', clients.display_name, clients.company_name,
        (SELECT string_agg(concat_ws(' ', m.value, CASE WHEN m.kind = 'phone' THEN m.normalized END), ' ')
           FROM client_contact_methods m WHERE m.client_id = clients.id),
        (SELECT string_agg(concat_ws(' ', p.label, p.address_line1, p.address_line2, p.city, p.region, p.postal_code), ' ')
           FROM properties p WHERE p.client_id = clients.id)),
      NFC), '#{FROM}', '#{TO}')),
    'ß', 'ss'), 'ẞ', 'ss'), 'æ', 'ae'), 'Æ', 'ae'), 'œ', 'oe'), 'Œ', 'oe')
  SQL

  def up
    max = select_value("SELECT max(id) FROM clients").to_i
    (0..max).step(BATCH) do |from|
      execute "UPDATE clients SET search_text = #{SEARCH_TEXT} WHERE erased_at IS NULL AND id > #{from} AND id <= #{from + BATCH}"
    end
  end

  def down; end
end
