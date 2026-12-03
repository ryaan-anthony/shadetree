# getshadetree.com zone settings the app depends on.
#
# Email Address Obfuscation (Scrape Shield) rewrites every email address in the app's pages to
# "[email protected]" plus a script that decodes it, so messages like "We've sent a link to
# maria@example.com" showed the placeholder (QA round 3, R3-46; Shadetree #588). The app shows
# addresses only to the people they belong to, behind sign-in or a client link, so there is
# nothing for it to protect. Off for the whole zone (production and staging share it).
#
# Only the settings listed here are managed; the others stay as set in the dashboard. Removing
# this resource puts back the values the zone had before it was first applied.
# Provider v4 (pinned in backend.tf). v5 replaces this resource with one `cloudflare_zone_setting`
# per setting (setting_id = "email_obfuscation", value = "off"): move it when upgrading.
resource "cloudflare_zone_settings_override" "getshadetree" {
  zone_id = var.getshadetree_zone_id

  settings {
    email_obfuscation = "off"
  }
}
