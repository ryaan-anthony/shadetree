# PLT-30 (owner, 2026-12-21): the Send page's email preview is the real email (the document's
# mailer, its template and layout) as it would go with what's typed, shown in a sandboxed frame.
# The email's own inline styles are its look, so the preview page alone allows them; it runs no
# script, takes no links anywhere (they're removed), and may be framed only by the app.
module EmailPreviewing
  extend ActiveSupport::Concern

  included do
    content_security_policy(only: %i[new create]) { |policy| policy.frame_src :self }
    content_security_policy(only: :email_preview) do |policy|
      policy.style_src :unsafe_inline
      policy.frame_ancestors :self
      policy.script_src :none
    end
    before_action(only: :email_preview) { request.content_security_policy_nonce_directives = [] }
  end

  # GET draws it with the usual wording (the Send page's to start with); POST with what's typed,
  # under quote_send[...], a name the logs filter (config/initializers/filter_parameter_logging.rb).
  def email_preview
    subject, message = request.post? ? params.fetch(:quote_send, {}).permit(:subject, :message).values_at(:subject, :message) : usual_wording
    mail = mailer_for_preview.with(**preview_params, business_id: current_business.id, preview: true, logo_path: preview_logo_path,
                                   subject:, message:).sent.message
    html = (mail.html_part || mail).body.decoded
    response.headers["X-Frame-Options"] = "SAMEORIGIN"
    render html: html.gsub(/\shref="[^"]*"/, "").html_safe, layout: false # rubocop:disable Rails/OutputSafety -- our own mail template
  end

  private

  def preview_logo_path
    branding = preview_document.details.branding
    url_for(branding.logo(:email)) if branding.logo?
  rescue StandardError
    nil
  end
end
