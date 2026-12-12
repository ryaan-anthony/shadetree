require "test_helper"

class Admin::BusinessesControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = User.new(
      email: "business_test@example.com",
      password: "password123",
      password_confirmation: "password123",
      confirmed_at: Time.current
    )
    @user.skip_confirmation_notification!
    @user.save!

    sign_in @user
  end

  teardown do
    Operator.delete_all
    Business.destroy_all
    User.destroy_all
  end

  # NEW ACTION TESTS

  test "should display business creation form" do
    get new_admin_business_path
    assert_response :success
    assert_select "h1", /Name your business|Create another business/
  end

  test "unauthenticated user cannot access new business form" do
    sign_out @user
    get new_admin_business_path
    assert_redirected_to new_user_session_path
  end

  # CREATE ACTION TESTS

  test "should create business with valid data" do
    assert_difference("Business.count") do
      post admin_business_path, params: {
        business: {
          name: "Test Business",
          industry: "landscaping"
        }
      }
    end

    business = Business.last
    assert_equal "Test Business", business.name
    assert_equal "landscaping", business.industry
    assert_equal @user.id, business.owner_id
    assert_redirected_to edit_admin_workflow_path(from: "setup") # #621
    assert_equal "Test Business is ready.", flash[:notice]
  end

  test "every active operator is emailed about a new business (OPS-02)" do
    Operator.grant!(users(:one))
    Operator.grant!(users(:two))
    revoked = User.create!(email: "former-op@example.com", password: "password123", confirmed_at: Time.current)
    Operator.grant!(revoked).revoke!(by: users(:one))

    assert_enqueued_emails(2) do
      post admin_business_path, params: { business: { name: "Fresh Cuts", industry: "landscaping" } }
    end
    business = Business.find_by!(name: "Fresh Cuts")
    jobs = enqueued_jobs.select { |job| job["arguments"].first == "OperatorMailer" }
    assert_equal 2, jobs.size
    assert(jobs.all? { |job| job["arguments"].last["params"]["business_id"] == business.id })
  end

  test "no operator email when the business isn't created (OPS-02)" do
    Operator.grant!(users(:one))
    assert_no_enqueued_emails do
      post admin_business_path, params: { business: { name: "Minimal Business" } }
    end
  end

  test "should require an industry at setup (ACC-02)" do
    assert_no_difference("Business.count") do
      post admin_business_path, params: { business: { name: "Minimal Business" } }
    end
    assert_response :unprocessable_content
    assert_select "#business_industry[aria-invalid='true']"
  end

  test "a missing industry says so at the top and keeps what was typed, with no business made (#589)" do
    post admin_business_path, params: { business: { name: "Oak & Ash Remodeling", industry: "", timezone: "America/Denver" } }
    assert_response :unprocessable_content
    assert_select "#business-not-created[role=alert]", /isn't set up yet.*Industry helps us set things up/m
    assert_select "#business_name[value=?]", "Oak & Ash Remodeling"
    assert_select "select[name='business[timezone]'] option[selected][value=?]", "America/Denver"
    assert_empty @user.reload.businesses

    get admin_root_path
    assert_redirected_to new_admin_business_path, "an account with no business always comes back here"
    follow_redirect!
    assert_select "h1", "Name your business"
    assert_select ".page-lede", /Your account is ready/
  end

  test "the new trades can be chosen at setup (#589)" do
    %w[remodeling tree_care chimney gutters tile moving].each { assert Industry.find(_1), _1 }
    get new_admin_business_path
    assert_select "#business_industry option[value=tree_care]", "Tree care"
    post admin_business_path, params: { business: { name: "High Limb Tree Co", industry: "tree_care" } }
    assert_equal "tree_care", @user.reload.businesses.last.industry
  end

  test "should reject business without name" do
    assert_no_difference("Business.count") do
      post admin_business_path, params: {
        business: {
          name: "",
          industry: "landscaping"
        }
      }
    end

    assert_response :unprocessable_content
    assert_select "#business_name[aria-invalid='true']"
  end

  test "should reject invalid industry" do
    assert_no_difference("Business.count") do
      post admin_business_path, params: {
        business: {
          name: "Test Business",
          industry: "invalid_industry"
        }
      }
    end

    assert_response :unprocessable_content
  end

  # EDIT ACTION TESTS

  test "should display business edit form" do
    business = Business.create!(
      name: "Existing Business",
      owner: @user
    )

    get edit_admin_business_path
    assert_response :success
    assert_match /Business Profile|Basic Information/i, response.body
  end

  test "cannot edit without business" do
    get edit_admin_business_path
    assert_redirected_to new_admin_business_path
  end

  # UPDATE ACTION TESTS

  test "should update business with valid data" do
    business = Business.create!(
      name: "Original Name",
      owner: @user
    )

    patch admin_business_path, params: {
      business: {
        name: "Updated Name",
        email: "updated@example.com",
        phone: "555-1234",
        industry: "maintenance"
      }
    }

    business.reload
    assert_equal "Updated Name", business.name
    assert_equal "updated@example.com", business.email
    assert_equal "maintenance", business.industry
    assert_redirected_to edit_admin_business_path
    assert_equal "Settings saved. We emailed a link to updated@example.com. Clients see it once it's confirmed.", flash[:notice] # #673
  end

  test "should reject update with blank name" do
    business = Business.create!(
      name: "Original Name",
      owner: @user
    )

    patch admin_business_path, params: {
      business: {
        name: ""
      }
    }

    assert_response :unprocessable_content
    business.reload
    assert_equal "Original Name", business.name
  end

  # AUTHORIZATION TESTS

  test "user can only manage their own business" do
    other_user = User.new(
      email: "other@example.com",
      password: "password123",
      password_confirmation: "password123",
      confirmed_at: Time.current
    )
    other_user.skip_confirmation_notification!
    other_user.save!

    other_business = Business.create!(
      name: "Other Business",
      owner: other_user
    )

    # Current user creates their own business
    post admin_business_path, params: {
      business: { name: "My Business" }
    }

    # Should create a new business for current user, not affect other's
    assert_not_equal "My Business", other_business.reload.name
  end
end
