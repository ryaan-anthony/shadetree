require "application_system_test_case"

# #652: the new-job form on a phone (360 px). Enter (or Go) in "Add a service" adds the
# highlighted service, or does nothing, and never creates the job; names wrap instead of being
# cut off; the form shows a running total; a phone number typed in the client search starts the
# New client form; and the confirm-email banner is one line after its first view.
class JobFormOnAPhoneTest < ApplicationSystemTestCase
  LONG_NAME = "Lawn mowing, edging and blowing, front and back yards".freeze

  setup do
    @business = businesses(:one)
    Tenancy.with_business(@business) do
      CatalogItem.create!(name: "Hedge trimming", unit: "hour", unit_price: "60")
      CatalogItem.create!(name: LONG_NAME, unit: "visit", unit_price: "45.50")
    end
    visit new_user_session_path
    sign_in_with_form(users(:one).email)
    assert_text "Home"
    page.current_window.resize_to(360, 740) # signed in at desktop width: on a phone, Home is in the menu
  end

  teardown do
    page.current_window.resize_to(1400, 1400) # the browser is shared: later tests expect desktop width
  end

  def jobs = Tenancy.with_business(@business) { Job.count }

  test "Rosa adds services with Enter, sees the total, and creates the job only with Create job" do
    before = jobs
    visit new_admin_job_path

    # A caller's number typed in the client search carries into New client.
    find("input[placeholder='Search by name, phone, email or address']").fill_in(with: "555-777-1234")
    assert_text "No matching clients"
    click_on "New client"
    within("dialog[open]") do
      assert_field "Phone", with: "555-777-1234" # waits: the form loads into the modal
      assert_text "Email or phone (at least one)"
      fill_in "Name", with: "José Núñez"
      click_on "Add client"
    end
    assert_no_selector "dialog[open]"
    assert_text "José Núñez"

    fill_in "Title", with: "Spring cleanup"
    assert_selector "#job-running-total", text: "$0.00"

    search = find_field("Add a service")
    search.fill_in(with: "hedge")
    assert_selector "[role=option][aria-selected=true]", text: "Hedge trimming"
    search.send_keys(:enter)
    assert_equal "Hedge trimming", find("[data-line-field=name]").value
    assert_current_path new_admin_job_path
    assert_equal before, jobs, "Enter added the service; it didn't create the job"
    assert_selector "#job-running-total", text: "$60.00"

    search.fill_in(with: "zzz")
    assert_text "No matching services"
    search.send_keys(:enter)
    assert_current_path new_admin_job_path
    assert_equal before, jobs, "no match: Enter does nothing"
    assert_equal 1, all("[data-line-field=name]").size

    search.fill_in(with: "")
    search.send_keys("trim", :enter) # Go before the results land: their best match is added
    assert_selector "#job-running-total", text: "$120.00"
    assert_equal [ "Hedge trimming", "Hedge trimming" ], all("[data-line-field=name]").map(&:value)
    assert_current_path new_admin_job_path

    search.fill_in(with: "edging")
    option = find("[role=option]", text: LONG_NAME) # the whole name, wrapped
    assert option.evaluate_script("this.scrollWidth <= this.clientWidth"), "the name wraps inside the list"
    option.click
    assert_selector "#job-running-total", text: "$165.50"
    all("[data-line-field=quantity]").last.fill_in(with: "2")
    assert_selector "#job-running-total", text: "$211.00"
    assert_operator page.evaluate_script("document.documentElement.scrollWidth - document.documentElement.clientWidth"), :<=, 0, "nothing wider than the phone"

    click_on "Create job"
    assert_text "Spring cleanup"
    assert_equal before + 1, jobs
  end
end
