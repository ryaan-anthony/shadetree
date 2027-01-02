# Plans (BIL-01). Operators change plans without a deploy (until the operator console, OPS-02):
#   bin/rails plans:list
#   bin/rails plans:set PLAN=free LIMIT=clients_served VALUE=10   # VALUE=unlimited for no limit
#   bin/rails plans:set PLAN=pro FEATURE=sms VALUE=true
#   bin/rails plans:set PLAN=pro FIELD=monthly_price VALUE=54     # or annual_price, name, public…
#   bin/rails plans:comp BUSINESS=<uid> LIMIT=clients_served VALUE=50 # one business's override
#   bin/rails plans:sync                                           # add plans missing from the database
#   bin/rails plans:over_team PLAN=pro SIZE=5                      # who'd be over a smaller team size (#615)
# Every db:prepare (each deploy runs one) adds plans missing from the database and never
# overwrites existing ones, except on staging (APP_ENVIRONMENT=staging, set by Kamal), where it
# re-applies db/seeds/plans.yml to every seeded plan: staging's data isn't kept and its plans must
# match the seed (owner, 2026-12-12). Production keeps operators' edits.
Rake::Task["db:prepare"].enhance { Rake::Task["plans:prepare_sync"].invoke } if Rake::Task.task_defined?("db:prepare")

module PlanTasks
  module_function

  # VALUE is required; only "unlimited" means no limit.
  def value(raw)
    abort "Give VALUE= (a number, unlimited, true or false)" if raw.nil? || raw.empty?

    case raw.to_s
    when "unlimited" then nil
    when "true" then true
    when "false" then false
    when /\A\d+\z/ then raw.to_i
    else raw
    end
  end

  def set(record, column)
    key = ENV["LIMIT"] || ENV["FEATURE"]
    record[column] = record[column].merge(key => value(ENV["VALUE"]))
  end
end

namespace :plans do
  desc "Load db/seeds/plans.yml (OVERWRITE=1 replaces existing plans)"
  task sync: :environment do
    written = Plan.sync!(overwrite: ENV["OVERWRITE"] == "1")
    puts written.any? ? "Wrote plans: #{written.join(", ")}" : "Plans already up to date (OVERWRITE=1 to replace)"
  end

  desc "What db:prepare runs: plans:sync, with OVERWRITE on staging (APP_ENVIRONMENT=staging)"
  task prepare_sync: :environment do
    staging = ENV["APP_ENVIRONMENT"] == "staging"
    written = Plan.sync!(overwrite: staging)
    puts written.any? ? "Wrote plans: #{written.join(", ")}#{" (staging: re-applied the seed)" if staging}" : "Plans already up to date"
  end

  desc "List plans with their prices, limits and features"
  task list: :environment do
    Plan.order(:position, :id).each do |plan|
      puts "#{plan.key}#{" (default)" if plan.default}#{" (hidden)" unless plan.public}: #{plan.name}, #{plan.monthly_price.format}/mo, #{plan.annual_price.format}/yr"
      puts "  limits: #{Plan::LIMITS.keys.map { "#{_1}=#{plan.limits.fetch(_1, nil) || "unlimited"}" }.join(", ")}"
      puts "  features: #{plan.features.select { _2 }.keys.join(", ").presence || "none"}"
    end
  end

  desc "Change a plan: PLAN=key and LIMIT=, FEATURE= or FIELD= with VALUE="
  task set: :environment do
    plan = Plan.find_by!(key: ENV.fetch("PLAN"))
    if ENV["LIMIT"] then PlanTasks.set(plan, :limits)
    elsif ENV["FEATURE"] then PlanTasks.set(plan, :features)
    elsif %w[monthly_price annual_price].include?(ENV["FIELD"]) then plan["#{ENV["FIELD"]}_cents"] = Money.parse(ENV.fetch("VALUE"), plan.currency).cents
    elsif ENV["FIELD"] == "public"
      abort "public is true or false" unless %w[true false].include?(ENV["VALUE"])
      plan.public = ENV["VALUE"] == "true"
    elsif %w[name description position provider_monthly_price provider_annual_price].include?(ENV["FIELD"]) then plan[ENV["FIELD"]] = ENV.fetch("VALUE")
    else abort "Give LIMIT=, FEATURE= or FIELD= (monthly_price, annual_price, name, description, public, position, provider_monthly_price, provider_annual_price)"
    end
    plan.save!
    puts "#{plan.key} saved."
  end

  desc "Override one business's limit or feature: BUSINESS=uid and LIMIT= or FEATURE= with VALUE= (CLEAR=1 removes it)"
  task comp: :environment do
    business = Business.find_by!(uid: ENV.fetch("BUSINESS"))
    group = ENV["LIMIT"] ? "limits" : "features"
    key = ENV["LIMIT"] || ENV.fetch("FEATURE")
    allowed = group == "limits" ? Plan::LIMITS : Plan::FEATURES
    abort "Unknown #{group.singularize} #{key}" unless allowed.key?(key)
    overrides = business.plan_overrides.deep_dup
    overrides[group] ||= {}
    ENV["CLEAR"] == "1" ? overrides[group].delete(key) : overrides[group][key] = PlanTasks.value(ENV["VALUE"])
    business.update!(plan_overrides: overrides)
    puts "#{business.name}: #{overrides.inspect}"
  end

  # #615: before lowering a plan's team size (Pro from 10 to 5 with OVERWRITE=1 plans:sync), the
  # businesses on it (trials included) with more people than SIZE, counting active members and
  # pending invitations as the limit does. Give one a team_members override with plans:comp, or
  # let #579's freeze apply.
  desc "List businesses on PLAN (trials included) with more than SIZE people, active plus invited"
  task over_team: :environment do
    plan = Plan.find_by!(key: ENV.fetch("PLAN", "pro"))
    size = Integer(ENV.fetch("SIZE"), 10)
    over = Business.where(plan:).order(:id).filter_map do |business|
      used = business.entitlements.used(:team_members)
      [ business, used ] if used > size
    end
    puts "#{over.size} business#{"es" unless over.size == 1} on #{plan.name} with more than #{size} people:"
    over.each { |business, used| puts "  #{business.uid}  #{business.name}  #{used} people  #{business.billing_status}#{" (override: #{business.plan_overrides.dig("limits", "team_members").inspect})" if business.plan_overrides.dig("limits")&.key?("team_members")}" }
  end
end
