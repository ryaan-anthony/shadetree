# CI's "Upgrade from the previous release" job (ADR 0033): after the previous release's database was
# migrated by this code and its after-deploy tasks ran, today's code must read it. Loads a few records
# of every model, in every business, and checks that every after-deploy task ran.
#   bin/rails runner script/ci/upgrade_smoke.rb
Rails.application.eager_load!
models = ApplicationRecord.descendants.reject(&:abstract_class?).select(&:table_exists?).sort_by(&:name)
abort "no models found" if models.empty?

Tenancy.across_businesses(reason: "CI upgrade check: read every model after migrating") do
  businesses = Business.all.to_a
  abort "the previous release's seeds made no business" if businesses.empty?
  read = 0
  models.each do |model|
    scopes = model.column_names.include?("business_id") ? businesses.map { |business| model.where(business_id: business.id) } : [ model.all ]
    scopes.each do |scope|
      scope.order(model.primary_key => :desc).limit(3).each do |record|
        record.attributes.each_key { record.public_send(_1) if record.respond_to?(_1) }
        read += 1
      end
    end
  rescue StandardError => e
    abort "reading #{model.name} failed after the upgrade: #{e.class}: #{e.message}"
  end
  puts "Read #{read} records of #{models.size} models across #{businesses.size} businesses."
end

pending = DeployTask.pending
abort "after-deploy tasks did not run: #{pending.map(&:label).join(", ")}" if pending.any?
failed = DeployTask.where(ran_at: nil)
abort "after-deploy tasks failed: #{failed.map { "#{_1.version}_#{_1.name}: #{_1.error}" }.join("; ")}" if failed.any?
puts "Every after-deploy task ran (#{DeployTask.done.count})."
