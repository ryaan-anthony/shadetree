# #625: settings operators change in the console that apply to the whole platform, one row each,
# such as how long support ticket files are kept.
class CreatePlatformSettings < ActiveRecord::Migration[8.1]
  def change
    create_table :platform_settings do |t|
      t.string :key, null: false, index: { unique: true }
      t.jsonb :value
      t.timestamps
    end
  end
end
