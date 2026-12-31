# #625: a setting operators change in the console that applies to the whole platform, such as
# how long support ticket files are kept. One row per key; a key with no row has its default.
# Not business-owned: only the console and platform jobs read it.
class PlatformSetting < ApplicationRecord
  DEFAULTS = {
    "support_file_retention_days" => 365,
    # NTF-06: one phone line sends for every business, so it's paced like a busy person's.
    "texts_per_minute" => 10, "texts_per_day" => 800, "texts_paused" => false,
    "text_messages" => "auto" # "on" or "off" once an operator says; until then TextGateway.on? decides
  }.freeze

  validates :key, inclusion: { in: DEFAULTS.keys }, uniqueness: true

  def self.get(key) = (find_by(key: key.to_s)&.value || DEFAULTS.fetch(key.to_s))

  def self.set!(key, value)
    setting = find_or_initialize_by(key: key.to_s)
    setting.update!(value:)
    value
  rescue ActiveRecord::RecordNotUnique
    retry
  end
end
