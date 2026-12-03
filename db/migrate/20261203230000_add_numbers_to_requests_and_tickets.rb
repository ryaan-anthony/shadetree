# #591: requests and support tickets get per-business numbers like quotes do: R-0001 and T-0001.
# Existing rows are numbered in each business's order of creation (there is no production data to
# keep; dev and staging get sensible numbers), and each business's sequence continues from there.
# Past 9999 the number grows (R-12345), as DocumentNumber.format does; lpad alone would cut it.
class AddNumbersToRequestsAndTickets < ActiveRecord::Migration[8.1]
  TABLES = { service_requests: [ "request", "R" ], support_tickets: [ "support_ticket", "T" ] }.freeze

  def up
    TABLES.each do |table, (kind, prefix)|
      add_column table, :number, :string
      execute <<~SQL.squish
        UPDATE #{table} SET number = numbered.number FROM (
          SELECT id, '#{prefix}-' || lpad(n::text, greatest(4, length(n::text)), '0') AS number
          FROM (SELECT id, row_number() OVER (PARTITION BY business_id ORDER BY created_at, id) AS n FROM #{table}) counted
        ) numbered WHERE numbered.id = #{table}.id
      SQL
      execute <<~SQL.squish
        INSERT INTO document_sequences (business_id, kind, last_value, created_at, updated_at)
        SELECT business_id, '#{kind}', count(*), CURRENT_TIMESTAMP, CURRENT_TIMESTAMP FROM #{table} GROUP BY business_id
        ON CONFLICT (business_id, kind) DO UPDATE SET last_value = EXCLUDED.last_value
      SQL
      change_column_null table, :number, false
      add_index table, %i[business_id number], unique: true
    end
  end

  def down
    TABLES.each do |table, (kind, _prefix)|
      remove_column table, :number
      execute "DELETE FROM document_sequences WHERE kind = '#{kind}'"
    end
  end
end
