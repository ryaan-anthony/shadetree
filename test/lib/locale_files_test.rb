require "test_helper"

# PLT-24 (#604): every translated locale file has the same keys as its English twin, so a string
# can't be added in one language and forgotten in the other. Words whose English lives in data
# (marketing_data.es.yml) are checked against that data instead.
class LocaleFilesTest < ActiveSupport::TestCase
  LOCALES = Rails.root.join("config/locales")
  OTHER = (I18n.available_locales - [ I18n.default_locale ]).map(&:to_s)

  # "a.b.c" for every leaf, with a list's items as a.b.0, a.b.1… (lists of strings or hashes).
  def keys(value, prefix = nil)
    case value
    when Hash then value.flat_map { |key, child| keys(child, [ prefix, key ].compact.join(".")) }
    when Array then value.each_with_index.flat_map { |child, index| keys(child, "#{prefix}.#{index}") }
    else [ prefix ]
    end
  end

  def load(path, locale) = YAML.safe_load_file(path).fetch(locale)
  # The %{names} a string interpolates, so a translation can't drop or rename one.
  def interpolations(value) = keys(value).zip(leaves(value)).to_h { |key, text| [ key, text.to_s.scan(/%\{(\w+)\}/).flatten.sort ] }

  def leaves(value)
    case value
    when Hash then value.values.flat_map { leaves(_1) }
    when Array then value.flat_map { leaves(_1) }
    else [ value ]
    end
  end

  test "each translated file has an English twin with the same keys and the same %{names}" do
    OTHER.each do |locale|
      files = Dir[LOCALES.join("*.#{locale}.yml")].reject { _1.end_with?("marketing_data.#{locale}.yml") }
      assert files.any?, "no #{locale} locale files"
      files.each do |path|
        english_path = path.sub(/\.#{locale}\.yml\z/, ".en.yml")
        name = File.basename(path)
        assert File.exist?(english_path), "#{name} has no English twin"
        english, translated = load(english_path, "en"), load(path, locale)
        assert_equal [], keys(english) - keys(translated), "#{name} is missing keys"
        assert_equal [], keys(translated) - keys(english), "#{name} has keys English doesn't"
        english_names, translated_names = interpolations(english), interpolations(translated)
        # An error's full-message format may leave out the field's name ("%{message}") where a language reads better so.
        differ = english_names.reject { |key, names| translated_names[key] == names || (key.end_with?(".format") && translated_names[key] == [ "message" ]) }.keys
        assert_equal [], differ, "#{name}: these use other %{names} than English"
      end
    end
  end

  test "the marketing files have a Spanish twin" do
    %w[marketing users contact forms formats].each do |area|
      assert LOCALES.join("#{area}.es.yml").exist?, "#{area}.es.yml is missing"
    end
  end

  test "Spanish for data has every industry, plan feature, plan limit and seeded plan, and nothing else" do
    data = load(LOCALES.join("marketing_data.es.yml"), "es")
    assert_equal Industry.keys.sort, data["industries"].keys.sort
    assert_equal Plan::FEATURES.keys.sort, data["plan_features"].keys.sort
    assert_equal Plan::LIMITS.keys.sort, data["plan_limits"].keys.sort
    assert_equal YAML.safe_load_file(Plan::SOURCE).keys.sort, data["plan_descriptions"].keys.sort
    assert_empty data.fetch("plan_names", {}).keys - YAML.safe_load_file(Plan::SOURCE).keys, "plan_names only names seeded plans"
  end
end
