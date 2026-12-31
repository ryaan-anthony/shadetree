# NTF-06: every 3 minutes, reads the gateway's own inbox, so a text its webhook couldn't deliver
# (the app was down) still arrives, once. It's also how we know the gateway is reachable. Texts we
# have are then deleted from it, because the SIM holds only a few dozen.
class CheckTextInboxJob < ApplicationJob
  queue_as :default

  # Left in the inbox this long after we store it, so its webhook copy is matched first.
  REMOVE_AFTER = 10.minutes

  def perform
    return unless TextGateway.configured?

    gateway = TextGateway.adapter
    texts = gateway.inbox
    # Oldest first: a STOP and a START mean what the last one says.
    texts.sort_by { _1.received_at || Time.current }.each { IncomingText.receive(sender: _1.sender, body: _1.body, gateway_key: _1.key, received_at: _1.received_at) }
    stored = IncomingText.where(gateway_key: texts.map(&:key), created_at: ..REMOVE_AFTER.ago).pluck(:gateway_key).to_set
    return unless PlatformSetting.uncached { TextGateway.on? } # switched off meanwhile: they may be another environment's now

    gateway.remove(texts.select { stored.include?(_1.key) }.map(&:id))
    TextGatewayHealth.checked
  rescue TextGateway::Error => error
    TextGatewayHealth.checked(error.message)
  end
end
