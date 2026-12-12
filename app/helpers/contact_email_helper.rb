module ContactEmailHelper
  # #673: under a saved business or location email that isn't confirmed yet: what clients see
  # meanwhile, and a way to send the link again.
  def unconfirmed_email_help(record)
    return if record.email.blank? || record.email_changed? || record.email_confirmed?

    shown = record.is_a?(Location) ? record.business.contact_email : record.contact_email
    meanwhile = shown ? "Until then, clients see #{shown} and replies go there." : "Until then, clients don't see an email."
    safe_join([ "Not confirmed yet: we emailed a link to it. #{meanwhile} ",
                link_to("Send the link again", admin_contact_email_confirmation_path(location: (record.uid if record.is_a?(Location))),
                        data: { turbo_method: :post }, class: "underline") ])
  end
end
