# #580 (owner, 2026-12-02): business names and handles can't pass for payment, bank or platform
# brands, so a business can't pose as one to its clients ("PayPal Billing" sending a fake "Pay
# now" link). Checked on sign-up and on rename (Business validation).
#
# The text is normalised first: case, accents and Unicode look-alikes (NFKC, then a map for
# Cyrillic, Greek and other letters that look Latin), common swaps (0 for o, $ for s, @ for a),
# the I/l/1 confusion read both ways, and, in a second form, "vv" for w and "rn" for m.
# Spacing and punctuation don't count. Then (owner, 2026-12-02, after review):
#
# - DISTINCTIVE brands match anywhere in the letters ("paypalbilling", "PayPaǀ", "VVells Fargo").
# - GENERIC brands are ordinary words, so they only match beside or run together with a money word
#   ("Chase Bank", "StripeBilling", "VisaPay"); "Fair & Square Roofing" and "Chase Lawn Care" pass.
# - Short ones that hide inside ordinary words (Zelle in "Gazelle", IRS in "First", Amex) match as
#   a whole word, or run together with a money word ("ZellePay", "IRSrefund").
# - Shadetree matches as the word "shadetree" (or run together with a money word) only, so
#   "Shade Tree Lawn" passes.
#
#   BrandBlocklist.match("PayPaI Billing") # => "PayPal"
#   BrandBlocklist.match("Oakline Lawn")   # => nil
#
# The list lives here; add to it in a pull request.
module BrandBlocklist
  DISTINCTIVE = {
    "PayPal" => %w[paypal], "Venmo" => %w[venmo], "Cash App" => %w[cashapp], "Wells Fargo" => %w[wellsfargo],
    "Bank of America" => %w[bankofamerica], "Capital One" => %w[capitalone], "American Express" => %w[americanexpress],
    "Mastercard" => %w[mastercard], "Apple Pay" => %w[applepay], "Google Pay" => %w[googlepay]
  }.freeze
  WORDS = { "Zelle" => %w[zelle], "IRS" => %w[irs], "American Express" => %w[amex] }.freeze
  OWN = "shadetree"
  GENERIC = { "Square" => %w[square], "Chase" => %w[chase], "Stripe" => %w[stripe], "Visa" => %w[visa], "Citi" => %w[citi] }.freeze

  MONEY = /\A(?:pay|payments?|billing|bank|cards?|invoices?|refunds?|accounts?|wallet|transfers?|checkout)\z/
  MONEY_PART = "(?:pay(?:ments?)?|billing|bank|cards?|invoices?|refunds?|accounts?|wallet|transfers?|checkout)"

  LOOKALIKES = {
    "а" => "a", "в" => "b", "е" => "e", "ё" => "e", "к" => "k", "м" => "m", "н" => "h", "о" => "o", "р" => "p", "с" => "c", "т" => "t",
    "у" => "y", "х" => "x", "ј" => "j", "ѕ" => "s", "ԁ" => "d", "ԛ" => "q", "ԝ" => "w", "ь" => "b", "п" => "n", "г" => "r",
    "α" => "a", "β" => "b", "ε" => "e", "κ" => "k", "ν" => "v", "ο" => "o", "ρ" => "p", "τ" => "t", "υ" => "u", "χ" => "x",
    "ω" => "w", "μ" => "u", "η" => "n", "ѵ" => "v", "ɑ" => "a", "ɡ" => "g", "ʏ" => "y",
    "0" => "o", "3" => "e", "4" => "a", "5" => "s", "7" => "t", "$" => "s", "@" => "a", "€" => "e", "8" => "b"
  }.freeze
  # Read as "l" in one pass and "i" in the other: Latin I and 1, Cyrillic і and ӏ, dotless ı,
  # the click ǀ, small roman numeral ⅼ, |, !, ι.
  AMBIGUOUS = /[1Iіїӏıǀⅼ|!ιΙІ]/

  # The brand the text passes for, or nil.
  def self.match(text)
    return if text.blank?

    forms(text.to_s).each do |words|
      joined = words.join
      DISTINCTIVE.each { |brand, keys| return brand if keys.any? { joined.include?(_1) } }
      WORDS.each { |brand, keys| return brand if keys.any? { |key| word_or_with_money?(words, key) } }
      GENERIC.each { |brand, keys| return brand if keys.any? { |key| with_money?(words, key) } }
      return "Shadetree" if words.any? { _1 == OWN || _1.match?(Regexp.new("\\A(?:#{OWN}#{MONEY_PART}|#{MONEY_PART}#{OWN})\\z")) }
    end
    nil
  end

  # The message a form shows.
  def self.message(brand) = "can't include #{brand} or look like it, so clients aren't misled. Choose a name of your own"

  # Lowercase words, normalised, in each reading: the ambiguous characters as "l" then as "i",
  # each also with "vv" read as w and "rn" as m.
  def self.forms(text)
    base = text.unicode_normalize(:nfkc)
    %w[l i].flat_map do |reading|
      plain = base.gsub(AMBIGUOUS, reading).downcase.unicode_normalize(:nfkd).gsub(/\p{Mn}/, "") # accents off: "Páypal"
      plain = plain.each_char.map { LOOKALIKES.fetch(_1, _1) }.join
      [ plain, plain.gsub("vv", "w").gsub("rn", "m") ].map { _1.split(/[^a-z]+/).reject(&:empty?) }
    end.uniq
  end

  # The key as a word (or spelled out over several, "P a y p a l"), or run together with a money word.
  def self.word_or_with_money?(words, key) = phrase?(words, key) || with_money?(words, key)

  # The key beside a money word ("chase bank", "bank chase"), or run together with one
  # ("chasebank", "visapay"), spaced out or not.
  def self.with_money?(words, key)
    joined_words = words.each_index.flat_map { |i| (i...words.size).map { |j| [ words[i..j].join, i, j ] } }
    joined_words.any? do |run, i, j|
      next true if run.match?(Regexp.new("\\A(?:#{key}#{MONEY_PART}|#{MONEY_PART}#{key})\\z"))
      next false unless run == key

      (i.positive? && words[i - 1].match?(MONEY)) || (j < words.size - 1 && words[j + 1].match?(MONEY))
    end
  end

  # The key as consecutive words ("cash app") or one word.
  def self.phrase?(words, key)
    (0...words.size).any? do |start|
      run = +""
      words[start..].each do |word|
        run << word
        break true if run == key
        break false unless key.start_with?(run)
      end == true
    end
  end
  private_class_method :forms, :word_or_with_money?, :with_money?, :phrase?
end
