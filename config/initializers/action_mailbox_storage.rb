# ADR 0033: raw support email is stored under its own key prefix in the bucket, where a lifecycle
# rule (infra/r2.tf) is a safety net behind Action Mailbox's 14-day incineration (OPS-05).
# Action Mailbox stores the message itself; this changes only the key it's stored under.
# test/models/storage_purge_test.rb fails if an upgrade stops this from applying.
module InboundEmailStorageKey
  private

  def create_and_upload_raw_email!(source)
    ActiveStorage::Blob.create_and_upload!(io: StringIO.new(source), filename: "message.eml", content_type: "message/rfc822",
                                           service_name: ActionMailbox.storage_service, key: StoragePurge.key(:inbound_emails))
  end
end

ActiveSupport.on_load(:action_mailbox_inbound_email) { singleton_class.prepend(InboundEmailStorageKey) }
