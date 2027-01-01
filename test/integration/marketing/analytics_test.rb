require "test_helper"

# MKT-04: page views are reported only by public pages, to us, when configured (never in development or
# test), and the funnel's app steps are sent from the server with no personal data.
class MarketingAnalyticsTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  def with_analytics(&)
    env = { "ANALYTICS_HOST" => "http://plausible.example.net:8000", "ANALYTICS_DOMAIN" => "getshadetree.com", "APP_ENVIRONMENT" => "production" }
    env.each { ENV[_1] = _2 }
    Rails.configuration.x.analytics = true
    yield
  ensure
    env.each_key { ENV.delete(_1) }
    Rails.configuration.x.analytics = false
  end

  def replacing_http_start(implementation)
    original = Net::HTTP.method(:start)
    Net::HTTP.define_singleton_method(:start, &implementation)
    yield
  ensure
    Net::HTTP.define_singleton_method(:start, original)
  end

  test "off by default: no page views and no events" do
    get root_path
    assert_select "meta[name=page-views]", false
    assert_no_enqueued_jobs(only: AnalyticsEventJob) do
      post user_registration_path, params: { user: { first_name: "Ana", email: "ana@example.com", password: "long enough phrase", terms_of_service: "1" }, **form_guard_params("sign-up") }
    end
  end

  test "only production has it: staging runs the same image and settings, and stays off" do
    with_analytics do
      assert Analytics.enabled?
      [ "staging", nil ].each do |name|
        ENV["APP_ENVIRONMENT"] = name
        assert_not Analytics.enabled?, name.inspect
      end
    end
    workflow = YAML.load_file(Rails.root.join(".github/workflows/deploy.yml"))["jobs"]["deploy"]["env"]
    %w[ANALYTICS_HOST ANALYTICS_DOMAIN].each { assert_match(/environment == 'production' && .* \|\| '' }}\z/, workflow.fetch(_1)) }
  end

  test "browsers are never told where Plausible is, and the security policy lets nothing of it in" do
    with_analytics do
      get pricing_path
      assert_no_match(/plausible/i, response.headers["Content-Security-Policy"] + response.body)
    end
  end

  test "when configured, only marketing pages and sign-up report their views, never the staff app or client pages" do
    with_analytics do
      get pricing_path
      assert_select "meta[name=page-views][content='/page-views']"
      get new_user_registration_path
      assert_select "meta[name=page-views]", 1
      invitation = as_business(businesses(:one)) { Invitation.create!(email: "new@example.com", role: "technician", invited_by: users(:one)) }
      get invitation_path(invitation.token)
      assert_select "meta[name=page-views]", false, "no token reaches analytics"
      sign_in users(:one)
      get admin_root_path
      assert_select "meta[name=page-views]", false
      get edit_user_registration_path
      assert_select "meta[name=page-views]", false
      business = businesses(:one)
      business.update!(request_form_enabled: true)
      get public_request_path(business.handle)
      assert_select "meta[name=page-views]", false
    end
  end

  test "sign-up, a new business and the first quote sent are sent as events, with no ids or personal data" do
    with_analytics do
      assert_enqueued_with(job: AnalyticsEventJob, args: [ "Sign-up Completed", "https://getshadetree.com/app/signed-up", "Agent/1", "127.0.0.1" ]) do
        post user_registration_path, params: { user: { first_name: "Ana", email: "ana@example.com", password: "long enough phrase", terms_of_service: "1" }, **form_guard_params("sign-up") },
                                     headers: { "User-Agent" => "Agent/1" }
      end
      sign_out :user
      assert_enqueued_with(job: AnalyticsEventJob, args: [ "Business Created", "https://getshadetree.com/app/business-created", "Agent/1", "127.0.0.1" ]) do
        sign_in users(:one)
        post admin_business_path, params: { business: { name: "New Crew", industry: "cleaning" } }, headers: { "User-Agent" => "Agent/1" }
      end
      business = Business.find_by!(name: "New Crew")
      business.update!(phone: "555-0100") # #519: sending needs a phone or email
      quote = as_business(business) do
        client = Client.create!(display_name: "Maria", contact_methods_attributes: [ { kind: "email", value: "maria@example.com" } ])
        Quote.start(client:).tap { _1.sync_line_items([ { "key" => "a", "name" => "Cleanup", "quantity" => "1", "unit_price" => "100", "taxable" => "0" } ]); _1.save! }
      end
      assert_enqueued_with(job: AnalyticsEventJob, args: [ "First Quote Sent", "https://getshadetree.com/app/first-quote-sent", "", "127.0.0.1" ]) do
        post admin_quote_send_path(quote), params: { channel: "email", quote_send: { to: "maria@example.com", subject: "Quote", message: "Hi" } }
      end
      assert_no_enqueued_jobs(only: AnalyticsEventJob) { post admin_quote_send_path(quote), params: { channel: "link" } }
      quote2 = as_business(business) { Quote.start(client: quote.client).tap { _1.sync_line_items([ { "key" => "a", "name" => "More", "quantity" => "1", "unit_price" => "5", "taxable" => "0" } ]); _1.save! } }
      assert_no_enqueued_jobs(only: AnalyticsEventJob) { post admin_quote_send_path(quote2), params: { channel: "link" } }
    end
  end

  def report(path, referrer: nil, **options)
    post page_views_path, params: { path:, referrer: }.to_json, headers: { "Content-Type" => "application/json", "User-Agent" => "Agent/1" }, **options
    assert_response :no_content
  end

  test "a page view is passed on with only its page, campaign and the other site it came from" do
    with_analytics do
      assert_enqueued_with(job: AnalyticsEventJob, args: [ "pageview", "https://getshadetree.com/pricing?utm_source=flyer", "Agent/1", "127.0.0.1", {}, "https://news.example.com/" ]) do
        report "/pricing?email=ana@example.com&utm_source=flyer", referrer: "https://news.example.com/story?user=ana"
      end
      [ root_path, "/es/pricing", help_path, legal_path, new_user_registration_path ].each do |path|
        assert_enqueued_jobs(1, only: AnalyticsEventJob) { report path }
      end
      assert_enqueued_with(job: AnalyticsEventJob, args: [ "pageview", "https://getshadetree.com/pricing", "Agent/1", "127.0.0.1", {}, nil ]) do
        report "/pricing", referrer: "https://getshadetree.com/c/private-token"
      end
    end
  end

  test "a page has one address, and a browser's name can hold anything" do
    with_analytics do
      assert_enqueued_with(job: AnalyticsEventJob, args: [ "pageview", "https://getshadetree.com/pricing", "Agent é", "127.0.0.1", {}, nil ]) do
        post page_views_path, params: { path: "/pricing/" }.to_json, headers: { "User-Agent" => "Agent \xC3\xA9\xFF".b }
      end
      assert_response :no_content
      assert_no_enqueued_jobs(only: AnalyticsEventJob) { report "/pricing.json" }
    end
  end

  test "anything but one of our public pages is dropped, with the same answer" do
    with_analytics do
      assert_no_enqueued_jobs(only: AnalyticsEventJob) do
        [ admin_root_path, "/admin/clients", "/ops", "/users/edit", "/users/sign_in", "/nowhere", "https://elsewhere.example.com/pricing", "//elsewhere.example.com/pricing", "not an address", "", nil, [ "/pricing" ] ].each { report _1 }
        [ "", "[]", "nope", "x" * 10_000 ].each { |body| post page_views_path, params: body, headers: { "Content-Type" => "application/json" } }
        assert_response :no_content
      end
    end
    assert_no_enqueued_jobs(only: AnalyticsEventJob) { report "/pricing" }
  end

  test "the controllers named for page views are the ones whose pages opt in" do
    views = Dir[Rails.root.join("app/views/**/*.erb")].select { File.read(_1).match?(/content_for :analytics, "on"/) }
    folders = views.map { File.dirname(_1).delete_prefix("#{Rails.root}/app/views/").sub("devise/", "users/") }.uniq
    assert_equal Analytics::PAGES.sort, folders.sort
  end

  test "a failed sign-up sends nothing, and a bare host leaves analytics off" do
    with_analytics do
      assert_no_enqueued_jobs(only: AnalyticsEventJob) do
        post user_registration_path, params: { user: { first_name: "", email: "bad", password: "x", terms_of_service: "1" }, **form_guard_params("sign-up") }
      end
      [ "stats.example.com", "https://stats.example.com/path", "file:///etc" ].each do |host|
        ENV["ANALYTICS_HOST"] = host
        assert_not Analytics.enabled?, host
      end
    end
  end

  test "the job posts the event to Plausible and never fails the app" do
    with_analytics do
      sent = nil
      fake = Object.new.tap { |o| o.define_singleton_method(:request) { |r| sent = r } }
      fake.define_singleton_method(:request) { |r| sent = r; Net::HTTPOK.new("1.1", "202", "Accepted") }
      replacing_http_start(->(*, **, &block) { block.call(fake) }) do
        AnalyticsEventJob.perform_now("Sign-up Completed", "https://getshadetree.com/app/signed-up", "Agent/1", "203.0.113.4")
      end
      assert_equal "/api/event", sent.path
      assert_equal({ "name" => "Sign-up Completed", "url" => "https://getshadetree.com/app/signed-up", "domain" => "getshadetree.com" }, JSON.parse(sent.body))
      assert_equal "203.0.113.4", sent["X-Plausible-IP"], "X-Forwarded-For loses to Cloudflare's CF-Connecting-IP"
      replacing_http_start(->(*, **, &block) { block.call(fake) }) do
        AnalyticsEventJob.perform_now("pageview", "https://getshadetree.com/pricing", "Agent/1", "203.0.113.4", {}, "https://news.example.com/")
      end
      assert_equal({ "name" => "pageview", "url" => "https://getshadetree.com/pricing", "domain" => "getshadetree.com", "referrer" => "https://news.example.com/" }, JSON.parse(sent.body))
      # #614: an event from the server alone has no visitor, and carries its few properties.
      replacing_http_start(->(*, **, &block) { block.call(fake) }) do
        AnalyticsEventJob.perform_now("Moved to Free", "https://getshadetree.com/app/moved-to-free", "", "", { "reason" => "trial_ended" })
      end
      assert_equal({ "name" => "Moved to Free", "url" => "https://getshadetree.com/app/moved-to-free", "domain" => "getshadetree.com", "props" => { "reason" => "trial_ended" } },
                   JSON.parse(sent.body))
      assert_nil sent["X-Plausible-IP"]
      assert_nil sent["X-Forwarded-For"]
      assert_equal "Shadetree", sent["User-Agent"]
      replacing_http_start(->(*, **) { raise Errno::ECONNREFUSED }) do
        assert_nothing_raised { AnalyticsEventJob.perform_now("Sign-up Completed", "u", "a", "1.2.3.4") }
      end
    end
  end
end
