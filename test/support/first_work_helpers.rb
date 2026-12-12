# ACC-05 / #618: the setup checklist's work steps done from real data: a quote sent and approved,
# a visit booked on its job and a payment recorded (with Quotes off, the same without the quote).
#
#   serve_first_client!(business, by: users(:one))   # returns the client
module FirstWorkHelpers
  def serve_first_client!(business, by:, client: nil)
    as_business(business) do
      client ||= Client.create!(display_name: "Maria Lopez", contact_methods_attributes: [ { kind: "phone", value: "5125550100" } ])
      line = [ { "key" => "a", "name" => "Mowing", "quantity" => "1", "unit_price" => "40" } ]
      if business.quotes_on?
        quote = Quote.start(client:).tap { _1.sync_line_items(line) }.tap(&:save!)
        quote.mark_sent!(by:, channel: "link")
        quote.record_response!(:approve, by:, signer_name: client.display_name, message: "Phone")
      end
      job = quote&.jobs&.reload&.first || Job.create!(client:, title: "Mowing")
      job.visits.new(scheduled_on: business.today + 1, timing: "anytime", duration_minutes: 60).schedule!(by:)
      invoice = Invoice.start(client:).tap { _1.sync_line_items(line) }.tap(&:save!)
      invoice.record_payment!(by:, amount: "40", payment_method: "cash", received_on: business.today)
      client
    end
  end
end

ActiveSupport.on_load(:active_support_test_case) { include FirstWorkHelpers }
