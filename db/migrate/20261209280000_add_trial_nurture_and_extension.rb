# #617: the trial's tips emails (day 1 and mid-trial, each once per business), a user's "Stop
# these tips", and the one self-serve 7-day extension a business may take.
class AddTrialNurtureAndExtension < ActiveRecord::Migration[8.1]
  def change
    add_column :businesses, :trial_tips_sent, :string, array: true, default: [], null: false
    add_column :businesses, :trial_extended_at, :datetime
    add_column :users, :trial_tips_off, :boolean, default: false, null: false
  end
end
