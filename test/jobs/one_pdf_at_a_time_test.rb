require "test_helper"
require "open3"
require_relative "../support/solid_queue_tables"

# #773: jobs that make PDFs take turns in the queue, so other email isn't held up (a
# client's approval email once took 20 minutes). A busy Chrome: quote_sends_test.rb.
class OnePdfAtATimeTest < ActiveSupport::TestCase
  include SolidQueueTables

  def email(mailer, action) = ClientMailDeliveryJob.new(mailer, action, "deliver_now", params: {}, args: [])

  test "jobs that make a PDF share one turn; other email has none" do
    pdf = [ QuotePdfJob.new(1, 2), email("QuoteMailer", "sent"), email("QuoteMailer", "approved"), email("InvoiceMailer", "sent") ]
    assert_equal [ "pdf" ], pdf.map(&:concurrency_key).uniq
    [ email("QuoteMailer", "change_order"), email("VisitMailer", "reminder"), email("ClientMailer", "test") ].each { assert_not _1.concurrency_limited?, _1.arguments.second }
  end

  test "every client email that attaches a document's PDF is on the list" do
    found = Dir[Rails.root.join("app/mailers/*.rb")].flat_map do |file|
      action = nil
      File.readlines(file).filter_map do |line|
        action = line[/\A  def (\w+)/, 1] || action
        [ File.basename(file, ".rb").camelize, action ] if line.include?(".current_pdf")
      end
    end
    assert_equal found.sort, ClientMailDeliveryJob::PDF_EMAILS.flat_map { |mailer, actions| actions.map { [ mailer, _1 ] } }.sort
  end

  test "in the queue: the second PDF waits, an email without one is ready" do
    with_solid_queue_tables do
      SolidQueue::Job.enqueue(QuotePdfJob.new(1, 2))
      SolidQueue::Job.enqueue(email("QuoteMailer", "approved"))
      SolidQueue::Job.enqueue(email("VisitMailer", "reminder"))
      jobs = SolidQueue::Job.order(:id).to_a
      assert_equal [ true, false, true ], jobs.map { _1.ready_execution.present? }
      assert jobs.second.blocked_execution
      assert_difference -> { SolidQueue::ReadyExecution.count }, 0, "the first one's turn goes to the second" do
        SolidQueue::ReadyExecution.claim("*", 1, 1)
        jobs.first.reload.claimed_execution.perform
      end
      assert jobs.second.reload.ready_execution
    end
  end

  test "PDF jobs waiting their turn count as a backlog" do
    with_solid_queue_tables do
      travel_to(1.hour.ago) { 2.times { SolidQueue::Job.enqueue(QuotePdfJob.new(1, _1)) } }
      SolidQueue::ReadyExecution.delete_all
      assert_equal 1, SolidQueue::BlockedExecution.count
      health = JobHealth.current
      assert_equal 1, health.backlog
      assert_in_delta 3600, health.oldest_wait, 5
    end
  end

  # Solid Queue 1.7.2 did it the other way round: a job caught by a deploy ran twice (#773).
  test "when the app stops, running jobs finish before the queue gives them to anyone else" do
    configuration = SolidQueue::Configuration.new(mode: :async, standalone: false)
    supervisor = SolidQueue::AsyncSupervisor.new(configuration)
    order = []
    %i[terminate_gracefully deregister stop_heartbeat run_exit_hooks].each { |step| supervisor.define_singleton_method(step) { order << step } }
    supervisor.send(:shutdown)
    assert_equal :terminate_gracefully, order.first
    assert_operator order.index(:terminate_gracefully), :<, order.index(:deregister)
  end

  test "Puma runs the queue as threads, and as processes when more than one is asked for" do
    { nil => :async, "1" => :async, "2" => :fork }.each do |concurrency, mode|
      env = { "SOLID_QUEUE_IN_PUMA" => "1", "JOB_CONCURRENCY" => concurrency }
      script = %(require "puma"; require "puma/configuration"; c = Puma::Configuration.new { _1.load "config/puma.rb" }; c.clamp; print c.final_options[:solid_queue_mode])
      out, status = Open3.capture2e(env, "bundle", "exec", "ruby", "-e", script, chdir: Rails.root.to_s)
      assert status.success?, out
      assert_equal mode.to_s, out.lines.last, "JOB_CONCURRENCY=#{concurrency.inspect}"
    end
  end
end
