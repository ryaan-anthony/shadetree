# PAY-09: reads a card payment's refunds from the provider again, when the first try failed just after
# the payment was recorded (OnlinePayments.record!).
class SyncRefundsJob < ApplicationJob
  queue_as :default
  retry_on PaymentGateway::Error, wait: :polynomially_longer, attempts: 5

  def perform(intent_id)
    account = Current.business&.payment_account or return

    OnlinePayments.sync_refunds!(account, intent_id)
  end
end
