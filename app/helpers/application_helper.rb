module ApplicationHelper
  # PLT-13: a short fingerprint of this page's form-action list. Settings → Plan, Billing and
  # Payments, and an invoice with Pay, add Stripe to it. Turbo keeps the first page's policy for
  # the whole visit, so the layout tracks this value and a page whose list differs loads in full;
  # otherwise "Keep Pro", reached through the sidebar, was blocked from going to Checkout.
  def csp_form_action_digest
    sources = Array(request.content_security_policy&.directives&.[]("form-action"))
    resolved = sources.flat_map { _1.respond_to?(:call) ? Array(controller.instance_exec(&_1)) : [ _1 ] }.compact
    Digest::SHA256.hexdigest(resolved.map(&:to_s).join(" "))[0, 16]
  end
end
