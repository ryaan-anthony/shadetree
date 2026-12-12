# #622: what a move to a smaller plan changes, kept so upgrading can put it back and the console can
# say why. A location the plan no longer covers is inactive (separate from archived: it finishes
# its open work but takes no new work); an automation over the plan's limit is paused; a member the
# plan's team size deactivated says so. The owner's choices on the downgrade summary (who stays,
# which location stays active) wait on the business until the new plan takes effect. A switch to a
# lower plan is scheduled in Stripe for the end of the paid period, and mirrored on the subscription
# so Settings → Plan can say "Moving to Pro on <date>".
class AddPlanDowngradeStates < ActiveRecord::Migration[8.1]
  def change
    add_column :locations, :inactive_at, :datetime
    add_column :automation_rules, :paused_over_limit_at, :datetime
    add_column :business_users, :deactivated_reason, :string
    add_column :businesses, :downgrade_choices, :jsonb, default: {}, null: false
    add_reference :subscriptions, :scheduled_plan, foreign_key: { to_table: :plans }, index: true
    add_column :subscriptions, :scheduled_interval, :string
    add_column :subscriptions, :scheduled_change_at, :datetime
    add_column :subscriptions, :stripe_schedule_id, :string
  end
end
