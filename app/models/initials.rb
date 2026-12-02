# Up to two initials from a name: the first letter or digit of each word (with its accents),
# skipping emoji and symbols, so "🌿Sam Rivera" and "1️⃣ Pizza Co" read "SR" and "PC" (SH-058).
# Used by avatars, the layout's initials and the business mark (Branding).
module Initials
  # A whole grapheme that is a letter or digit plus combining marks, but not an emoji's
  # presentation selector (U+FE0F) or keycap (U+20E3), which would make "1️⃣" an initial.
  LETTER = /\A[\p{L}\p{N}][\p{M}&&[^\u{FE0F}\u{20E3}]]*\z/

  def self.of(name)
    name.to_s.split.filter_map { |word| word.scan(/\X/).find { _1.match?(LETTER) } }.first(2).join.upcase
  end
end
