require "test_helper"
require "ripper"

# PLT-25 (owner, 2026-12-19): a checkbox is checked, not ticked (US wording). This reads every
# string the app can show: the help articles, the English locale files, and the string literals
# in app/ (Ruby, views with their text and attributes, JavaScript), comments left out. The ids
# and names that still say tick aren't shown to anyone and are allowed by name.
class UsWordingTest < ActiveSupport::TestCase
  TICK = /\b(?:un)?tick(?:ed|s|ing)?\b/i
  IDENTIFIERS = [
    /tick-count/, # the Stimulus controller counting the plan change's boxes
    /tick-\z/, # the job page's visit boxes: id="tick-<uid>"
    /no-tax-ticked|plan-change-ticked/ # element ids
  ].freeze

  def strings_in_ruby(source)
    Ripper.lex(source).filter_map { |(_, type, token)| token if type == :on_tstring_content }
  end

  def strings_in_view(source)
    strings_in_ruby(ActionView::Template::Handlers::ERB::Erubi.new(source).src)
  end

  def strings_in_js(source)
    code = source.gsub(%r{/\*.*?\*/}m, "").gsub(%r{(^|\s)//.*$}, "")
    code.scan(/"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'|`(?:\\.|[^`\\])*`/).map { _1.gsub(/\$\{[^}]*\}/, " ") } # not ${variables}
  end

  def ticks(text) = IDENTIFIERS.reduce(text) { |rest, name| rest.gsub(name, " ") }.scan(TICK)

  def strings(path)
    source = File.read(path)
    case File.extname(path)
    when ".rb" then strings_in_ruby(source)
    when ".erb" then strings_in_view(source)
    when ".js" then strings_in_js(source)
    else [ source ]
    end
  end

  test "the app's strings, help articles and English locales say check, not tick" do
    paths = Dir[Rails.root.join("app/**/*.{rb,erb,js}"), Rails.root.join("content/help/articles/*.md"), Rails.root.join("config/locales/*.en.yml")]
    found = paths.flat_map { |path| strings(path).flat_map(&method(:ticks)).map { "#{path.delete_prefix("#{Rails.root}/")}: #{_1}" } }

    assert_empty found, "Say check, checked or uncheck instead"
  end

  test "it reads Ruby strings in views, attributes and JavaScript, not comments or ids" do
    assert_equal [ "Untick" ], strings_in_view(%(<%= page_header "Create a job", lede: "Untick what this job won't do" %>)).flat_map { ticks(_1) }
    assert_equal [ "ticked" ], strings_in_view(%(<button title="Add ticked photos" id="no-tax-ticked">Go</button>)).flat_map { ticks(_1) }
    assert_equal [ "ticked" ], strings_in_js(%(// counts ticks\nout.textContent = `${ticked} places ticked`)).flat_map { ticks(_1) }
    assert_empty strings_in_ruby(%(# the ticked visits\nticked = visits.where(id:))).flat_map { ticks(_1) }
    assert_empty strings_in_view(%(<%# ticked by default %><input id="tick-<%= uid %>" data-controller="tick-count">)).flat_map { ticks(_1) }
  end
end
