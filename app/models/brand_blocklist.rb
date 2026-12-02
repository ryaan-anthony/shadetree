# #580 (owner, 2026-12-02): business names and handles can't carry well-known payment, bank and
# platform brands, so a business can't pass itself off as one to its clients ("PayPal Billing"
# sending a fake "Pay now" link). Checked on sign-up and on rename (Business validation).
#
# The text is normalised before matching: case, accents and Unicode look-alikes (NFKC, then a
# small map for Cyrillic and Greek letters that look Latin), common character swaps (0 for o,
# 1 for l or i, $ for s, @ for a) and spacing or punctuation ("Pay-Pal", "P a y p a l").
#
#   BrandBlocklist.match("PayPaI Billing") # => "PayPal"
#   BrandBlocklist.match("Oakline Lawn")   # => nil
#
# Most brands match as whole words, so "Gazelle Lawn" or "Pinstripe Painting" are fine; a few
# that never appear inside ordinary words also match when run together with others
# ("paypalbilling"). The list lives here; add to it in a pull request.
module BrandBlocklist
  # brand as shown => words it's matched as (lowercase, normalised)
  BRANDS = {
    "PayPal" => %w[paypal], "Stripe" => %w[stripe], "Venmo" => %w[venmo], "Cash App" => %w[cashapp], "Zelle" => %w[zelle],
    "Square" => %w[square], "Apple Pay" => %w[applepay], "Google Pay" => %w[googlepay gpay], "Chase" => %w[chase],
    "Bank of America" => %w[bankofamerica], "Wells Fargo" => %w[wellsfargo], "Citi" => %w[citi citibank], "Capital One" => %w[capitalone],
    "American Express" => %w[americanexpress amex], "Visa" => %w[visa], "Mastercard" => %w[mastercard], "IRS" => %w[irs],
    "Shadetree" => %w[shadetree]
  }.freeze

  # Run together with other words, these still read as the brand ("paypalbilling", "venmo-pay").
  DISTINCTIVE = %w[paypal venmo cashapp applepay googlepay bankofamerica wellsfargo capitalone americanexpress mastercard shadetree citibank].freeze

  # Letters that look Latin (Cyrillic, Greek) and common swaps, after NFKC.
  LOOKALIKES = {
    "а" => "a", "в" => "b", "е" => "e", "ё" => "e", "к" => "k", "м" => "m", "н" => "h", "о" => "o", "р" => "p", "с" => "c", "т" => "t",
    "у" => "y", "х" => "x", "і" => "i", "ї" => "i", "ј" => "j", "ѕ" => "s", "ԁ" => "d", "ԛ" => "q", "ԝ" => "w", "ӏ" => "l",
    "α" => "a", "β" => "b", "ε" => "e", "ι" => "i", "κ" => "k", "ν" => "v", "ο" => "o", "ρ" => "p", "τ" => "t", "υ" => "u", "χ" => "x",
    "0" => "o", "3" => "e", "4" => "a", "5" => "s", "7" => "t", "$" => "s", "@" => "a", "|" => "l", "!" => "i", "€" => "e"
  }.freeze

  # The brand the text passes for, or nil.
  def self.match(text)
    return if text.blank?

    variants(text.to_s).each do |words|
      joined = words.join
      BRANDS.each do |brand, forms|
        return brand if forms.any? { |form| phrase?(words, form) || (DISTINCTIVE.include?(form) && joined.include?(form)) }
      end
    end
    nil
  end

  # The message a form shows.
  def self.message(brand) = "can't include #{brand} or look like it, so clients aren't misled. Choose a name of your own"

  # Lowercase words, normalised, in two readings of the ambiguous characters: 1 and capital I as
  # "l" ("PayPa1", "PaypaI"), then as "i" ("C1ti").
  def self.variants(text)
    base = text.unicode_normalize(:nfkc)
    [ { "1" => "l", "I" => "l" }, { "1" => "i", "I" => "i" } ].map do |ambiguous|
      swapped = base.gsub(/[1I]/, ambiguous).downcase
      plain = swapped.unicode_normalize(:nfkd).gsub(/\p{Mn}/, "") # accents off: "Páypal"
      plain = plain.each_char.map { LOOKALIKES.fetch(_1, _1) }.join
      plain.split(/[^a-z]+/).reject(&:empty?)
    end.uniq
  end

  # The form appears as consecutive words ("pay pal", "cash app") or as one word.
  def self.phrase?(words, form)
    (0...words.size).any? do |start|
      run = +""
      words[start..].each do |word|
        run << word
        break true if run == form
        break false unless form.start_with?(run)
      end == true
    end
  end
  private_class_method :variants, :phrase?
end
