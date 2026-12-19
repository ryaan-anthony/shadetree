require "test_helper"

# PLT-25 (owner, 2026-12-19): a checkbox is checked, not ticked (US wording). This reads the help
# articles, the English locale files and the words between the tags of every view; strings
# built in Ruby or JavaScript are covered by their own tests.
class UsWordingTest < ActiveSupport::TestCase
  TICK = /\b(?:un)?tick(?:ed|s|ing)?\b/i

  def view_text(source)
    source.gsub(/<%.*?%>/m, " ").gsub(/[\w:-]+="[^"]*"/, " ")
  end

  test "help articles, English locales and view text say check, not tick" do
    found = Dir[Rails.root.join("content/help/articles/*.md"), Rails.root.join("config/locales/*.en.yml")].flat_map do |path|
      File.readlines(path).each_with_index.filter_map { |line, index| "#{path}:#{index + 1}" if line.match?(TICK) }
    end
    found += Dir[Rails.root.join("app/views/**/*.erb")].select { view_text(File.read(_1)).match?(TICK) }

    assert_empty found, "Say check, checked or uncheck instead"
  end
end
