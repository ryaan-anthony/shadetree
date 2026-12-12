# #673 (owner, D3, 2026-12-12): wording tech-support and payment scams use. In a business's first
# 14 days, finding it in an email's subject or message, a quote's or invoice's message or terms,
# the business's payment instructions or terms, or an email template holds the business's client
# email for Shadetree's quick check (Business#check_wording!), the way a rename does (#580). It's
# a hold, never a refusal: an operator releases it in minutes if it's innocent.
#
# Text is read as BrandBlocklist reads names (case, accents, look-alike letters, 0 for o), as
# plain words. Ordinary trade wording passes: "suspended ceiling", "remote start", "confirm your
# appointment".
#
#   ScamWording.match("Your Microsoft account will be suspended") # => "\"suspended\""
module ScamWording
  PATTERNS = {
    "gift cards" => /\b(?:gift ?cards?|google ?play ?cards?|itunes ?cards?|steam ?(?:wallet|cards?))\b/,
    "\"suspended\"" => /\b(?:account|subscription|licen[cs]e|membership)s?\b.{0,40}\bsuspend|\bsuspend(?:ed|ing)?\b.{0,40}\b(?:account|subscription|licen[cs]e|membership)/,
    "\"verify your account\"" => /\b(?:verify|confirm|validate) (?:your )?(?:account|identity|login|billing|payment details|card)\b/,
    "a remote-access tool" => /\b(?:any ?desk|team ?viewer|ultra ?viewer|screen ?connect|connectwise|log ?me ?in|rust ?desk|splashtop|supremo|ammyy|quick ?assist|remote desktop)\b/
  }.freeze

  # What the text has (a label from PATTERNS), or nil.
  def self.match(text)
    return if text.blank?

    BrandBlocklist.readings(text.to_s).each do |words|
      plain = words.join(" ")
      PATTERNS.each { |label, pattern| return label if plain.match?(pattern) }
    end
    nil
  end
end
