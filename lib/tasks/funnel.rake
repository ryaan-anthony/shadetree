# #614: fills the funnel's milestone timestamps for businesses that reached them before they were
# recorded. Idempotent (only empty ones are filled); sends no analytics events. Run once after
# the deploy that adds them.
namespace :funnel do
  desc "Fill businesses' first-* funnel timestamps from their records (idempotent)"
  task backfill: :environment do
    Funnel.backfill!.each { |column, count| puts "#{column}: #{count} filled" }
  end
end
