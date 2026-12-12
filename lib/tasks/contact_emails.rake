namespace :contact_emails do
  # #673: run once after deploy. Businesses and locations saved before confirmation existed start
  # unconfirmed (clients see the owner's sign-in email). The owner's own address is confirmed at
  # once; every other address gets its link. Safe to run again: confirmed ones are skipped.
  desc "Confirm or send a confirmation link for every business and location email saved before #673"
  task request_confirmation: :environment do
    results = Hash.new(0)
    Business.active.where.not(email: [ nil, "" ]).includes(:owner).find_each do |business|
      results[ContactEmailConfirmation.request(business, by: business.owner)] += 1
      Tenancy.with_business(business) do
        Location.where(primary: false, archived_at: nil).where.not(email: [ nil, "" ]).find_each do |location|
          location.confirm_email! if location.owners_own_email?
          results[ContactEmailConfirmation.request(location, by: business.owner)] += 1
        end
      end
    end
    puts results.except(nil).sort.map { |result, count| "#{result}: #{count}" }.join(", ").presence || "Nothing to confirm."
  end
end
