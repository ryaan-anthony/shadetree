# NTF-06: quarantined texts (junk, wrong numbers) are deleted after 30 days.
class PruneIncomingTextsJob < ApplicationJob
  queue_as :default

  def perform = IncomingText.prunable.in_batches.delete_all
end
