# #625: how much of its plan's storage_bytes a business uses. What counts is the files people
# upload (owner, 2026-12-09): job, visit and request photos (the request form's too), files on
# quotes, jobs and invoices, and team profile photos, with their resized copies (thumbnails and
# other variants). Generated PDFs, logos (and the copies sent documents keep), client import files,
# data exports and support ticket files never count.
#
# A file counts once per business however many records hold it (a request photo copied onto the
# quote and its job is one file). The use is kept on businesses.storage_bytes_used: worked out
# again whenever a counted file is attached or let go (config/initializers/storage_usage.rb), and
# for every business daily (StorageDailyJob), which also catches the few ways a file can leave
# without a hook (detach). Each count is made under the business's row lock, which uploads that
# add bytes hold too (Cap), so a count never overwrites a newer one and uploads can't pass the cap
# together. Until reconciled a business may show a little more than it uses, never less.
#
#   StorageUsage.refresh!(business)            # after a change
#   StorageUsage.room?(business, adding: 2.megabytes)
#   StorageUsage.full_message(business)
module StorageUsage
  # Record type => [table, attachment names]: the files that count.
  COUNTED = {
    "Visit" => [ "visits", %w[photos] ],
    "Job" => [ "jobs", %w[attachments] ],
    "Quote" => [ "quotes", %w[attachments] ],
    "Invoice" => [ "invoices", %w[attachments] ],
    "ServiceRequest" => [ "service_requests", %w[photos site_photos] ],
    "BusinessUser" => [ "business_users", %w[photo] ]
  }.freeze
  # Counted, but never deleted by the retention policy or "Clean up the oldest 10%" (owner,
  # 2026-12-09: team profile photos).
  KEPT = %w[BusinessUser].freeze
  VARIANT = "ActiveStorage::VariantRecord".freeze

  # The (business_id, blob_id) of every counted original, for one business or all.
  def self.originals_sql(business_id = nil, blob_id: nil, since: nil)
    COUNTED.map do |type, (table, names)|
      where = [ "a.record_type = #{connection.quote(type)}", "a.name IN (#{names.map { connection.quote(_1) }.join(", ")})" ]
      where << "r.business_id = #{Integer(business_id)}" if business_id
      where << "a.blob_id = #{Integer(blob_id)}" if blob_id
      where << "a.created_at >= #{connection.quote(since.utc)}" if since
      "SELECT r.business_id, a.blob_id FROM active_storage_attachments a JOIN #{table} r ON r.id = a.record_id WHERE #{where.join(" AND ")}"
    end.join(" UNION ")
  end

  # Bytes per business: the counted originals and their resized copies, each file once.
  def self.usage_sql(business_id = nil, since: nil)
    <<~SQL
      WITH originals AS (#{originals_sql(business_id, since:)}),
      files AS (
        SELECT business_id, blob_id FROM originals
        UNION
        SELECT o.business_id, va.blob_id FROM originals o
          JOIN active_storage_variant_records vr ON vr.blob_id = o.blob_id
          JOIN active_storage_attachments va ON va.record_type = #{connection.quote(VARIANT)} AND va.record_id = vr.id
      )
      SELECT f.business_id, COALESCE(SUM(b.byte_size), 0) AS bytes FROM files f
        JOIN active_storage_blobs b ON b.id = f.blob_id GROUP BY f.business_id
    SQL
  end

  def self.connection = ActiveRecord::Base.connection

  # What the business uses now, counted from its files.
  def self.count(business) = connection.select_rows(usage_sql(business_id_of(business))).to_h.fetch(business_id_of(business), 0).to_i

  # Bytes of counted files attached since a time (and still kept): the pace for Trend.
  def self.added_since(business, time) = connection.select_rows(usage_sql(business.id, since: time)).to_h.fetch(business.id, 0).to_i

  # Bytes the business's clean-ups and retention runs deleted since a time (files that were there
  # before the pace's window, so the pace is net growth).
  def self.cleaned_since(business, time) = Tenancy.with_business(business) { StorageCleanup.where(created_at: time..).sum(:bytes) }

  # Plain words for where a business stands and is heading (Settings → Storage): how full first
  # (from WARN_AT it's "nearly full", as the sidebar says), then its net pace over the last 3
  # months (or since it started), when there's enough to go on.
  def self.trend(business)
    entitlements = Entitlements.for(business)
    limit, used = entitlements.limit(:storage_bytes), entitlements.used(:storage_bytes)
    return "Your plan has no limit on photos and attachments." if limit.nil?
    return "You're out of space: new photos and attachments can't be added until you free some up or move to a bigger plan." if used >= limit

    nearly = used * 100 >= limit * Entitlements::WARN_AT
    level = "You've used #{used * 100 / limit}% of #{size(limit)}: nearly full."
    age_days = (Time.current - business.created_at) / 1.day
    if age_days < 14
      return nearly ? level : "It's too early to tell your pace: you've used #{size(used)} of #{size(limit)}."
    end

    window = [ age_days, 90 ].min
    net = added_since(business, window.days.ago) - cleaned_since(business, window.days.ago)
    return nearly ? "#{level} You haven't added more than you've deleted lately." : "You're well within your space." unless net.positive?

    months = (limit - used) / (net / (window / 30.0))
    pace = window >= 90 ? "At your pace over the last 3 months" : "At your pace so far"
    reach = months < 1 ? "within a month" : "in about #{months.round} #{"month".pluralize(months.round)}"
    if nearly then "#{level} #{pace}, you'll reach it #{reach}."
    elsif months > 24 then "You're well within your space."
    else "#{pace}, you'll reach #{size(limit)} #{reach}."
    end
  end

  # Works the business's use out again and keeps it, under the business's row lock: the count
  # starts after the lock is held, so it sees every upload committed before, and one waiting on
  # the lock counts again after. Returns the bytes.
  def self.refresh!(business)
    id = business_id_of(business) or return
    bytes = Business.transaction do
      Business.where(id:).lock.pick(:id) or next
      count(id).tap { Business.where(id:).update_all(storage_bytes_used: _1, storage_counted_at: Time.current) }
    end
    if bytes && business.is_a?(Business)
      business[:storage_bytes_used] = bytes
      business.clear_attribute_changes(%i[storage_bytes_used])
    end
    bytes
  end

  # Daily: every business's use, counted again one business at a time (refresh!, so a count
  # can't overwrite a newer one). Logs how many had drifted.
  def self.reconcile_all!
    drifted = 0
    Business.select(:id, :storage_bytes_used).find_each do |business|
      drifted += 1 if refresh!(business.id) != business.storage_bytes_used
    rescue StandardError => error
      Rails.error.report(error, context: { business_id: business.id })
    end
    StoragePurge.log("storage use reconciled: #{drifted} #{"business".pluralize(drifted)} corrected")
    drifted
  end

  # The business a counted attachment (or a resized copy of one) belongs to, or nil for one that
  # doesn't count.
  def self.business_id_for(attachment)
    if attachment.record_type == VARIANT
      blob_id = ActiveStorage::VariantRecord.where(id: attachment.record_id).pick(:blob_id) or return
      ActiveStorage::Attachment.where(blob_id:, record_type: COUNTED.keys).find_each do |original|
        found = business_id_for(original) and return found
      end
      nil
    elsif COUNTED.dig(attachment.record_type, 1)&.include?(attachment.name)
      Tenancy.across_businesses(reason: "storage: which business a file is counted for") do
        attachment.record_type.constantize.where(id: attachment.record_id).pick(:business_id)
      end
    end
  end

  # A counted file was attached or let go: the business's use is counted again once every
  # transaction has committed (a rolled-back upload changes nothing). Never raises: the daily
  # reconcile corrects a count that failed.
  def self.changed(attachment, business_id: nil)
    return if ActiveSupport::IsolatedExecutionState[:storage_usage_batched]

    business_id ||= business_id_for(attachment)
    return unless business_id

    ActiveRecord.after_all_transactions_commit { refresh_quietly(business_id) }
  rescue StandardError => error
    Rails.error.report(error, context: { attachment_id: attachment.id })
  end

  # Within the block, files attached or let go don't count the business again one by one: the
  # caller refreshes once at the end (FileRetention's deletions).
  def self.batched
    previous = ActiveSupport::IsolatedExecutionState[:storage_usage_batched]
    ActiveSupport::IsolatedExecutionState[:storage_usage_batched] = true
    yield
  ensure
    ActiveSupport::IsolatedExecutionState[:storage_usage_batched] = previous
  end

  def self.refresh_quietly(business_id)
    refresh!(business_id)
  rescue StandardError => error
    Rails.error.report(error, context: { business_id: })
  end

  # On ActiveStorage::Attachment (config/initializers/storage_usage.rb): Attachment#purge and
  # #purge_later delete the row without callbacks, and a destroyed record's attachments are gone
  # with it, so the business is found before the attachment goes.
  module AttachmentHooks
    def self.install(klass)
      return if klass < self

      klass.prepend(self)
      klass.after_create_commit { StorageUsage.changed(self) }
      klass.before_destroy { @storage_business_id = StorageUsage.business_id_for(self) unless ActiveSupport::IsolatedExecutionState[:storage_usage_batched] }
      klass.after_destroy_commit { StorageUsage.changed(self, business_id: @storage_business_id) if @storage_business_id }
    end

    def purge = StorageUsage::AttachmentHooks.letting_go(self) { super }
    def purge_later = StorageUsage::AttachmentHooks.letting_go(self) { super }

    def self.letting_go(attachment)
      return yield if ActiveSupport::IsolatedExecutionState[:storage_usage_batched]

      business_id = StorageUsage.business_id_for(attachment)
      yield.tap { StorageUsage.changed(attachment, business_id:) if business_id }
    end
  end

  def self.business_id_of(business) = business.is_a?(Business) ? business.id : business&.to_i

  # Bytes of files about to be attached that aren't stored yet (a file already held by another
  # record, such as a request photo ticked onto a quote, takes no more room).
  def self.new_bytes(record)
    COUNTED.fetch(record.class.name, [ nil, [] ]).last.sum do |name|
      change = record.attachment_changes[name] or next 0
      blobs = change.respond_to?(:blobs) ? change.blobs : [ change.try(:blob) ].compact
      blobs.reject(&:persisted?).sum { _1.byte_size.to_i }
    end
  end

  # Whether `adding` more bytes fit under the business's plan (always, without a limit).
  def self.room?(business, adding:) = Entitlements.for(business).within?(:storage_bytes, adding:)

  # Whether there's no room left at all (the request form hides its photos, upload buttons
  # become the notice).
  def self.full?(business) = !Entitlements.for(business).within?(:storage_bytes, adding: 1)

  # The refusal staff see when a file doesn't fit, with the next step they can take: people who
  # look after settings are sent to Storage; everyone else is told to ask an Owner.
  def self.full_message(business, membership: Current.membership)
    entitlements = Entitlements.for(business)
    limit, used = entitlements.limit(:storage_bytes), entitlements.used(:storage_bytes)
    next_step = if membership&.can?(:business_settings)
      "Delete files you don't need, or see Settings → Storage to clean up, export or upgrade."
    else
      "#{"Storage is full. " if used >= limit.to_i}Ask an Owner to free up space."
    end
    "There isn't room for this: your photos and attachments use #{size(used)} of the #{size(limit)} your #{entitlements.plan.name} plan includes. #{next_step}"
  end

  def self.size(bytes) = ActiveSupport::NumberHelper.number_to_human_size(bytes, precision: 3, significant: true, strip_insignificant_zeros: true)

  # Validation for records with counted files: what's being attached must fit.
  module Cap
    extend ActiveSupport::Concern

    included do
      validate :storage_has_room
    end

    private

    # Under the business's row lock (held until the save commits), counted afresh: two saves at
    # once take turns, so together they can't pass the cap, however many files each adds.
    def storage_has_room
      adding = StorageUsage.new_bytes(self)
      return if adding.zero? || business.nil?

      limit = Entitlements.for(business).limit(:storage_bytes)
      return if limit.nil?

      Business.where(id: business.id).lock.pick(:id)
      return if StorageUsage.count(business) + adding <= limit

      message = StorageUsage.full_message(business)
      # A profile photo's form shows its own errors ("Photo can't be added: …").
      is_a?(TeamProfile) ? errors.add(:photo, "can't be added: #{message.sub(/\AThere/, "there")}") : errors.add(:base, message)
    end
  end
end
