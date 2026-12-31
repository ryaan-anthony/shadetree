# NTF-06: a gateway for tests. It keeps what it was asked to send and answers with `results`, in turn.
class FakeTextGateway
  attr_reader :sent, :removed
  attr_accessor :results, :texts, :error

  def initialize = (@sent, @removed, @results, @texts = [], [], [], [])

  def send_text(number:, body:)
    sent << [ number, body ]
    outcome, code = results.shift || :sent
    TextGateway::Result.new(outcome:, parts: (1 if outcome == :sent), code:)
  end

  def inbox = error ? raise(TextGateway::Error, error) : texts
  def remove(ids) = removed.concat(ids)
end

module TextHelpers
  # Runs the block with a gateway, on production's rules (no approved list) unless told otherwise, and
  # texts switched on, as an operator would.
  def with_text_gateway(gateway = FakeTextGateway.new, env: { "APP_ENVIRONMENT" => "production" })
    TextGateway.test_adapter = gateway
    PlatformSetting.set!("text_messages", "on") if PlatformSetting.get("text_messages") == "auto"
    with_text_env(env) { yield gateway }
  ensure
    TextGateway.test_adapter = nil
  end

  # Not with_env: some tests have their own of that name.
  def with_text_env(values)
    before = values.keys.index_with { ENV[_1] }
    values.each { |name, value| ENV[name] = value }
    yield
  ensure
    before.each { |name, value| ENV[name] = value }
  end

  # NTF-07: the plan's texts switched on for a business, and hours that never hold one.
  def allow_texts!(business, any_time: true)
    business.update!(plan_overrides: business.plan_overrides.deep_merge("features" => { "sms" => true }), text_any_time: any_time)
  end

  # A client of the business with this number, who agreed to texts and has had a visit.
  def texting_client(business = businesses(:one), number: "2155550100", agreed: true, visited: true)
    Tenancy.with_business(business) do
      client = Client.joins(:contact_methods).find_by(client_contact_methods: { normalized: number }) ||
               Client.create!(display_name: "Texts #{number}", contact_methods_attributes: [ { kind: "phone", value: number } ]).tap { had_visit!(_1) if visited }
      TextConsent.give!(client, number:, source: "staff", how: "phone", wording: "Yes") if agreed
      client
    end
  end

  # A visit long done, so nothing's open with them, and nothing of it on their timeline.
  def had_visit!(client)
    job = Job.create!(client:, title: "Earlier work")
    job.visits.create!(scheduled_on: 60.days.ago.to_date, timing: "anytime", duration_minutes: 60).update_columns(status: "completed", completed_at: 60.days.ago)
    job.update_columns(status: "completed")
    client.events.delete_all
  end

  # A client can't be deleted while they have work.
  def without_visits!(client)
    jobs = Job.where(client_id: client.id)
    Visit.where(job_id: jobs.select(:id)).delete_all
    jobs.delete_all
    client.reload
  end

  # A text that nothing but the gateway and the queue can hold: the plan, the yes and the hours are in place.
  def queue_text(business = businesses(:one), to: "2155550100", kind: "visit_reminder", body: "See you tomorrow", **)
    allow_texts!(business)
    client = TextNumber.normalize(to)&.then { texting_client(business, number: _1) }
    Tenancy.with_business(business) { TextMessage.queue!(to:, kind:, body:, client:, **) }
  end

  # Every queued text, moving the clock past each wait.
  def send_all_texts(limit: 20)
    limit.times do
      wait = TextSender.send_next or return
      travel wait.seconds + 1
    end
  end

  def texted!(business, number: "2155550100", at: Time.current, kind: "visit_reminder")
    Tenancy.with_business(business) { TextMessage.create!(client: texting_client(business, number:, agreed: false), number:, kind:, body: "Hello", status: "sent", attempted_at: at, sent_at: at) }
  end

  def outcome(text) = TextMessage.across { TextMessage.find(text.id) }.then { [ _1.status, _1.reason ] }
end

ActiveSupport.on_load(:active_support_test_case) { include TextHelpers }
