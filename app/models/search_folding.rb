# CLI-02 (#494): accent-blind search. Search text and the words typed are both folded to
# lower-case letters without accents, so "nunez" finds "Núñez" and "núñez" finds "Nunez".
# Done with Postgres's built-in translate() rather than the unaccent extension, so it needs
# nothing installed and gives the same result in Ruby (`fold`) and in SQL (`sql`).
module SearchFolding
  # Latin letters with accents (Latin-1, Latin Extended-A and Romanian's Ș/Ț), each to its plain
  # letter, plus a few that don't decompose (ø, đ, ł, ı). Upper case is listed too and mapped
  # before lower-casing, so the fold doesn't depend on the database's collation (or on "İ"
  # lower-casing to two marks).
  SINGLE = [ *0xC0..0x17F, *0x218..0x21B ].each_with_object({}) do |code, map|
    char = code.chr(Encoding::UTF_8)
    plain = char.unicode_normalize(:nfd).gsub(/\p{Mn}/, "").downcase
    map[char] = plain if plain.match?(/\A[a-z]\z/)
  end.merge("Ø" => "o", "ø" => "o", "Đ" => "d", "đ" => "d", "Ł" => "l", "ł" => "l", "ı" => "i").freeze
  FROM = SINGLE.keys.join.freeze
  TO = SINGLE.values.join.freeze
  # Letters that become two.
  DOUBLE = { "ß" => "ss", "ẞ" => "ss", "æ" => "ae", "Æ" => "ae", "œ" => "oe", "Œ" => "oe" }.freeze
  # `sql` writes these into SQL as literals, so none may hold a quote or a backslash.
  [ FROM, TO, *DOUBLE.flatten ].each { raise ArgumentError, "SearchFolding: #{_1.inspect} can't be written into SQL" if _1.match?(/['\\]/) }

  def self.fold(text)
    DOUBLE.reduce(text.to_s.unicode_normalize(:nfc).tr(FROM, TO).downcase) { |folded, (from, to)| folded.gsub(from, to) }
  end

  # A condition: the column, folded, contains the folded query (LIKE, wildcards in it literal).
  def self.matches(column, query)
    arel(column).matches("%#{ActiveRecord::Base.sanitize_sql_like(fold(query))}%", nil, true)
  end

  # A CASE node ranking rows by how closely `column` matches the query: 0 when it starts with the
  # folded query, 1 when it contains it, else 2 (#495, CAT-03). The patterns go to the database as
  # bound values, never written into the SQL.
  def self.closeness(column, query)
    folded = ActiveRecord::Base.sanitize_sql_like(fold(query))
    bind = ->(pattern) { Arel::Nodes::BindParam.new(ActiveRecord::Relation::QueryAttribute.new("q", pattern, ActiveRecord::Type::String.new)) }
    Arel::Nodes::Case.new
      .when(arel(column).matches(bind.("#{folded}%"), nil, true)).then(0)
      .when(arel(column).matches(bind.("%#{folded}%"), nil, true)).then(1)
      .else(2)
  end

  # `fold` as an Arel node over `node` (a column), for queries built from typed words. Text that's
  # all ASCII is only lower-cased: translate() over the long table is what costs (#494 review:
  # ~10x faster on a 20k-row list where a tenth of the rows have accents).
  def self.arel(node)
    call = ->(name, *args) { Arel::Nodes::NamedFunction.new(name, args) }
    quoted = Arel::Nodes.method(:build_quoted)
    folded = call.("lower", call.("translate", call.("normalize", node, Arel.sql("NFC")), quoted.(FROM), quoted.(TO)))
    folded = DOUBLE.reduce(folded) { |expression, (from, to)| call.("replace", expression, quoted.(from), quoted.(to)) }
    non_ascii = Arel::Nodes::NotEqual.new(call.("octet_length", node), call.("char_length", node))
    Arel::Nodes::Case.new.when(non_ascii).then(folded).else(call.("lower", node))
  end

  # The same as SQL text over a fixed SQL expression (the stored client digest), with no
  # connection needed to build it; only this file's constants are written into it.
  def self.sql(sql)
    folded = "lower(translate(normalize(#{sql}, NFC), '#{FROM}', '#{TO}'))"
    DOUBLE.reduce(folded) { |expression, (from, to)| "replace(#{expression}, '#{from}', '#{to}')" }
  end
end
