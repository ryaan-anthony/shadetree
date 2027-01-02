# The router texting and the Messages page are gone (owner, 2027-01-01): texts go from the business's own
# phone (NTF-09). Nobody used them: production never had them, and staging has only tests. This can't be undone.
class RemoveRouterTexts < ActiveRecord::Migration[8.1]
  def up
    execute "DELETE FROM client_events WHERE kind IN ('text_sent', 'text_received')"
    execute "DELETE FROM notifications WHERE kind IN ('text_allowance', 'text_received', 'visit_text_received')"
    execute "DELETE FROM platform_settings WHERE key IN ('texts_per_minute', 'texts_per_day', 'texts_paused', 'text_messages')"
    execute "UPDATE service_requests SET source = 'other' WHERE source = 'text'"

    # A limit we no longer know would stop the business from saving.
    execute "UPDATE businesses SET plan_overrides = plan_overrides #- '{limits,texts}' WHERE jsonb_exists(plan_overrides -> 'limits', 'texts')"
    execute "UPDATE businesses SET plan_overrides = plan_overrides - 'limits' WHERE plan_overrides -> 'limits' = '{}'::jsonb"
    execute "UPDATE plans SET limits = limits - 'texts' WHERE jsonb_exists(limits, 'texts')"

    drop_table :incoming_texts
    drop_table :text_blocks
    drop_table :text_conversations
    drop_table :text_consents
    drop_table :text_messages
    drop_table :text_opt_outs

    change_table :businesses, bulk: true do |t|
      t.remove :texts_paused_at, :text_choices, :text_hours_from, :text_hours_until, :text_any_time,
               :text_notice_period, :text_notice_level, :text_idle_action, :text_idle_reply
    end
    remove_column :service_requests, :text_wording

    remove_check_constraint :service_requests, name: "service_requests_source"
    add_check_constraint :service_requests, "source IN ('form', 'phone', 'email', 'walk_in', 'other')", name: "service_requests_source"
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
