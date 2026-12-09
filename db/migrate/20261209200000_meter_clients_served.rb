# #615 (BIL-02): plans meter clients served, not quotes sent. A usage event now names its client,
# and visits scheduled and invoices sent are recorded alongside quotes sent, so a period's
# clients served is the distinct clients across them. Plain SQL only (AGENTS.md, Migrations).
#
# Existing events get their client; visits and invoices already out are recorded as of when they
# were booked or sent, so this period's count is right from the first deploy. The retired
# quotes_sent limit leaves plans and businesses' overrides (it's no longer a known key), Free gets
# its 10 clients served until the plans are re-applied (OVERWRITE=1 bin/rails plans:sync), and
# Starter is hidden: no longer offered, while a business still on it keeps working (BIL-04).
class MeterClientsServed < ActiveRecord::Migration[8.1]
  def up
    add_column :usage_events, :client_id, :bigint
    add_index :usage_events, %i[business_id occurred_at client_id], name: "index_usage_events_on_business_occurred_client"

    execute <<~SQL
      UPDATE usage_events SET client_id = quotes.client_id
      FROM quotes WHERE usage_events.subject_type = 'Quote' AND usage_events.subject_id = quotes.id AND usage_events.client_id IS NULL
    SQL
    execute <<~SQL
      INSERT INTO usage_events (business_id, kind, subject_type, subject_id, client_id, occurred_at, created_at, updated_at)
      SELECT invoices.business_id, 'invoice_sent', 'Invoice', invoices.id, invoices.client_id, invoices.sent_at, NOW(), NOW()
      FROM invoices WHERE invoices.sent_at IS NOT NULL
      ON CONFLICT (kind, subject_type, subject_id) DO NOTHING
    SQL
    execute <<~SQL
      INSERT INTO usage_events (business_id, kind, subject_type, subject_id, client_id, occurred_at, created_at, updated_at)
      SELECT visits.business_id, 'visit_scheduled', 'Visit', visits.id, jobs.client_id, visits.created_at, NOW(), NOW()
      FROM visits JOIN jobs ON jobs.id = visits.job_id
      ON CONFLICT (kind, subject_type, subject_id) DO NOTHING
    SQL

    execute "UPDATE plans SET limits = limits - 'quotes_sent' WHERE limits ? 'quotes_sent'"
    execute <<~SQL
      UPDATE plans SET limits = limits || '{"clients_served": 10}'::jsonb WHERE key = 'free' AND NOT limits ? 'clients_served'
    SQL
    execute "UPDATE plans SET public = FALSE WHERE key = 'starter'"
    execute <<~SQL
      UPDATE businesses SET plan_overrides = jsonb_set(plan_overrides, '{limits}', (plan_overrides -> 'limits') - 'quotes_sent')
      WHERE plan_overrides -> 'limits' ? 'quotes_sent'
    SQL
  end

  # Puts back the quote limits the plans had before (Free 5, Starter 30, Pro 150; Business had
  # none) and lists Starter again, so rolled-back code doesn't treat Free as unlimited. A business's
  # own quotes_sent override can't be recovered: re-comp it with plans:comp if one mattered.
  def down
    execute "UPDATE plans SET limits = (limits - 'clients_served' - 'storage_bytes') || jsonb_build_object('quotes_sent', CASE key WHEN 'free' THEN 5 WHEN 'starter' THEN 30 WHEN 'pro' THEN 150 END) WHERE key IN ('free', 'starter', 'pro')"
    execute "UPDATE plans SET limits = limits - 'clients_served' - 'storage_bytes' WHERE key NOT IN ('free', 'starter', 'pro')"
    execute "UPDATE plans SET public = TRUE WHERE key = 'starter'"
    execute <<~SQL
      UPDATE businesses SET plan_overrides = jsonb_set(plan_overrides, '{limits}', (plan_overrides -> 'limits') - 'clients_served' - 'storage_bytes')
      WHERE plan_overrides -> 'limits' ?| array['clients_served', 'storage_bytes']
    SQL
    execute "DELETE FROM usage_events WHERE kind IN ('invoice_sent', 'visit_scheduled')"
    remove_index :usage_events, name: "index_usage_events_on_business_occurred_client"
    remove_column :usage_events, :client_id
  end
end
