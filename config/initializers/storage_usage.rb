# #625: a business's storage use (StorageUsage) is counted again whenever one of its counted
# files is attached or let go.
Rails.application.config.to_prepare do
  StorageUsage::AttachmentHooks.install(ActiveStorage::Attachment)
end
