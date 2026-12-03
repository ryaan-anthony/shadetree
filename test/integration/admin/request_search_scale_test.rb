require "test_helper"

# #494: the request list's search folds accents in what clients asked for, which has no index, so
# it reads every request of the tab. Only text with accents is folded (the costly part), so a
# list of 10,000 long descriptions, a tenth of them accented, still answers well within budget.
# Timed end to end after a warm-up run, with a generous budget so shared CI runners don't flake:
# locally each takes 0.2-0.3 s, and folding every row instead took over 1.3 s.
class Admin::RequestSearchScaleTest < ActionDispatch::IntegrationTest
  REQUESTS = 10_000
  BUDGET = 1.0 # seconds per request

  setup do
    @business = businesses(:one)
    seed_requests
    sign_in users(:one)
    post switch_admin_business_path, params: { business: @business.uid }
  end

  test "searching 10,000 long descriptions, accented or not, stays within budget" do
    timed { post search_admin_service_requests_path, params: { q: "cloture", status: "new" }, headers: { "Turbo-Frame" => "request_results" } }
    assert_select "[data-results-summary]", "999 requests matching cloture"

    timed { post search_admin_service_requests_path, params: { q: "clôture 0042", status: "new" }, headers: { "Turbo-Frame" => "request_results" } }
    assert_select "[data-results-summary]", "1 request matching clôture 0042"

    timed { post search_admin_service_requests_path, params: { q: "gutter", status: "new" }, headers: { "Turbo-Frame" => "request_results" } }
    assert_select "[data-results-summary]", "9000 requests matching gutter"
  end

  private

  def timed
    yield
    ActiveRecord::Base.connection.clear_query_cache # the test's shared connection would answer the repeat from it
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    yield
    elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
    assert_response :success
    assert_operator elapsed, :<, BUDGET, "#{request.method} #{request.path} took #{(elapsed * 1000).round}ms"
  end

  def seed_requests
    as_business(@business) do
      client = Client.create!(display_name: "Maria Lopez", contact_methods_attributes: [ { kind: "phone", value: "5550100100" } ])
      first = ServiceRequest.create!(client:, source: "phone", description: "Fence repair")
      now = Time.current
      rows = Array.new(REQUESTS - 1) do |i|
        n = i + 1
        start = (n % 10).zero? ? "Réparation de clôture #{n.to_s.rjust(5, "0")} " : "Fence repair and gutter cleaning #{n} "
        { business_id: @business.id, uid: SecureRandom.base58(12), number: "R-#{(n + 1).to_s.rjust(5, "0")}", client_id: client.id, location_id: first.location_id,
          source: "phone", description: start + ("trim the hedges along the back fence, " * 4), created_at: now - n.minutes, updated_at: now }
      end
      rows.each_slice(2_000) { ServiceRequest.insert_all!(_1) }
    end
    ActiveRecord::Base.connection.execute("ANALYZE service_requests")
  end
end
