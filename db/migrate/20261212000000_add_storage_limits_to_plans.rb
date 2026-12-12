# #615/#625: plans meter photos and attachments (storage_bytes), but db:seed never overwrites a plan
# that exists, and MeterClientsServed gave existing plans only their clients_served. Plans created
# before #615 (staging's) had no storage_bytes, which reads as unlimited: storage wasn't enforced
# there and the pricing page's question on storage listed no sizes ("…attachments: ."). Each
# seeded plan without the key gets the size the owner set on 2026-12-09 (db/seeds/plans.yml); a plan
# that already has one keeps it. Plain SQL only (AGENTS.md, Migrations).
class AddStorageLimitsToPlans < ActiveRecord::Migration[8.1]
  SIZES = { "free" => 1_073_741_824, "pro" => 53_687_091_200, "business" => 161_061_273_600 }.freeze

  def up
    SIZES.each do |key, bytes|
      execute <<~SQL
        UPDATE plans SET limits = limits || jsonb_build_object('storage_bytes', #{Integer(bytes)}::bigint)
        WHERE key = #{connection.quote(key)} AND NOT limits ? 'storage_bytes'
      SQL
    end
  end

  # Can't tell a size added here from one an operator set since; the limits stay.
  def down; end
end
