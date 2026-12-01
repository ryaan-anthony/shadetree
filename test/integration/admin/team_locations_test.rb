require "test_helper"

# CAT-07 (#515): the Team page shows where each person works, read-only, once there's a second location.
class Admin::TeamLocationsTest < ActionDispatch::IntegrationTest
  setup do
    @business = businesses(:one)
    @business.update!(plan_overrides: { "features" => { "locations" => true }, "limits" => { "team_members" => nil } })
    sign_in users(:one)
    post switch_admin_business_path, params: { business: @business.uid }
    @owner = business_users(:one)
  end

  test "a single-location business sees nothing about locations on the Team page" do
    get admin_team_path
    assert_response :success
    assert_select "#locations_business_user_#{@owner.id}", 0
    assert_no_match "Not assigned", response.body
  end

  test "each person's active locations show beside their role" do
    tech = @business.business_users.find_by!(user: member_with_role(:technician))
    north, closed = as_business(@business) do
      [ Location.create!(name: "North yard"), Location.create!(name: "Old depot") ]
    end
    as_business(@business) do
      [ @business.primary_location, north, closed ].each { LocationMember.create!(location: _1, user_id: tech.user_id) }
      closed.update!(archived_at: Time.current)
    end

    get admin_team_path
    assert_select "#member-#{tech.uid} #locations_business_user_#{tech.id}", text: "Works at: #{@business.primary_location.name} and North yard"
    assert_select "#member-#{@owner.uid} #locations_business_user_#{@owner.id}", text: "Works at: Not assigned"
  end
end
