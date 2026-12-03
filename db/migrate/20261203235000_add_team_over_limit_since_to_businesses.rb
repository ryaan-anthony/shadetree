# #579: when a business went over its plan's team size (active members and pending invitations),
# for the operator console's "days over". Kept by TeamLimit.sync! and its hourly sweep.
class AddTeamOverLimitSinceToBusinesses < ActiveRecord::Migration[8.1]
  def change
    add_column :businesses, :team_over_limit_since, :datetime
    add_index :businesses, :team_over_limit_since, where: "team_over_limit_since IS NOT NULL"
  end
end
