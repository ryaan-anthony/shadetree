require "test_helper"

# PLT-23 (ADR 0030): the admin restyle reaches the staff app only. Two snapshots, both recorded
# from the code before PLT-23:
#
# - Styles (plt23_unchanged_styles.json), whatever renders where: every rule in the kit and base
#   stylesheets outside the staff scope, keyed by its @media/@layer chain, and every theme token's
#   value. A changed, removed or added unscoped rule fails, and so does a token whose value
#   changed, apart from the staff shell's own (STAFF_ONLY classes, STAFF_ONLY_TOKENS), which no
#   other surface renders (checked below).
# - Markup (plt23_unchanged_surfaces.json): the operator console, the marketing site and client
#   pages render with no .staff, no staff-shell class, and the same kit classes as before.
#
# A later spec that restyles one of these surfaces on purpose re-records the one it changes:
#   RECORD=styles bin/rails test test/integration/unchanged_surfaces_test.rb
#   RECORD=markup bin/rails test test/integration/unchanged_surfaces_test.rb
class UnchangedSurfacesTest < ActionDispatch::IntegrationTest
  include ClientLinkDocumentHelpers

  STYLES = Rails.root.join("test/fixtures/files/plt23_unchanged_styles.json")
  MARKUP = Rails.root.join("test/fixtures/files/plt23_unchanged_surfaces.json")
  SHEETS = %w[app/assets/tailwind/components.css app/assets/tailwind/base.css].freeze
  THEME = "app/assets/tailwind/theme.css".freeze
  # Classes only the staff app's layout renders: its shell, the guided tour and the content area.
  STAFF_ONLY = /\.(?:side|quota|biz-|shell|topbar|tour|content(?![\w-]))[\w-]*/
  STAFF_ONLY_TOKENS = %w[spacing-sidebar].freeze

  # Every rule in a stylesheet as "@layer … | @media … | selectors { declarations }", comments
  # removed and whitespace squished, from a walk of its braces (so a rule's at-rule chain counts).
  def self.rules(path)
    frames, text, out = [], +"", []
    Rails.root.join(path).read.gsub(%r{/\*.*?\*/}m, "").each_char do |char|
      case char
      when "{"
        frames.last[1] = true if frames.any?
        frames << [ text.split(";").last.to_s.squish, false ]
        text = +""
      when "}"
        header, parent = frames.pop
        out << (frames.map(&:first) + [ "#{header.split(",").map(&:squish).join(", ")} { #{text.squish} }" ]).join(" | ") unless parent
        text = +""
      else
        text << char
      end
    end
    out
  end

  # A selector part is in the staff scope only when it starts from a .staff ancestor.
  def self.scoped?(part) = part.match?(/\A(?:body)?\.staff(?![\w-])[\s>]/)

  # A rule's selector list, split at its top-level commas (not inside :is(th, td) or :not(a, b)).
  def self.selectors(rule)
    list, depth, part = [], 0, +""
    rule.split(" | ").last[/\A(.*?) \{/, 1].to_s.each_char do |char|
      depth += 1 if char == "("
      depth -= 1 if char == ")"
      next part << char unless char == "," && depth.zero?

      list << part.squish
      part = +""
    end
    list << part.squish
  end
  def self.unscoped?(rule) = !selectors(rule).all? { scoped?(_1) }
  def self.staff_only?(rule) = selectors(rule).all? { _1.match?(STAFF_ONLY) }

  def self.styles
    { "rules" => SHEETS.flat_map { rules(_1) }.select { unscoped?(_1) }.sort,
      "tokens" => Rails.root.join(THEME).read.scan(/--([a-z0-9-]+):\s*([^;]+);/).to_h { |name, value| [ name, value.squish ] } }
  end

  def self.kit_classes = @kit_classes ||= Rails.root.join(SHEETS.first).read.scan(/\.([a-zA-Z][\w-]*)/).flatten.to_set

  setup do
    create_test_document_table
    @business = businesses(:one)
    @business.update!(phone: "(555) 010-4477", brand_color: "#9a3412", handle: "oakline", request_form_enabled: true)
    @link = as_business(@business) { ClientLink.issue!(create_test_document(@business), actions: %w[approve]) }
  end

  test "outside the staff scope, the kit's and base rules and the theme's tokens are as they were before PLT-23" do
    now = self.class.styles
    if ENV["RECORD"] == "styles"
      STYLES.write(JSON.pretty_generate(now) + "\n")
      skip "recorded #{STYLES.relative_path_from(Rails.root)}"
    end

    before = JSON.parse(STYLES.read)
    removed = (before["rules"] - now["rules"]).reject { self.class.staff_only?(_1) }
    added = (now["rules"] - before["rules"]).reject { self.class.staff_only?(_1) }
    assert_empty removed, "rules changed or removed outside the staff scope:\n#{removed.join("\n")}"
    assert_empty added, "rules added outside the staff scope (scope them under .staff, ADR 0030):\n#{added.join("\n")}"
    changed = before["tokens"].reject { |name, value| now["tokens"][name] == value || name.in?(STAFF_ONLY_TOKENS) }
    assert_empty changed, "theme tokens changed or removed: #{changed.keys.join(", ")}"
  end

  test "the walk keeps a rule's at-rule chain, and only a .staff ancestor puts a rule in scope" do
    assert self.class.scoped?(".staff .card")
    assert self.class.scoped?("body.staff > .menu")
    assert_not self.class.scoped?("body:not(.staff) .card")
    assert_not self.class.scoped?(".staffing .card")
    assert self.class.staff_only?("@layer components | .quota-bar > span { display: block; }"), "a child combinator isn't the chain"
    assert_not self.class.unscoped?("@layer components | .staff .t :is(th, td):first-child { padding: 0; }"), "a comma inside :is() isn't a new selector"
    media = self.class.rules(SHEETS.first).grep(/\A@layer components \| @media \(min-width: 960px\) \| \.page-title \{/)
    assert_equal 1, media.size, "a rule inside @media is keyed with its chain"
  end

  def surfaces
    {
      "marketing home" => -> { get root_path },
      "pricing" => -> { get pricing_path },
      "terms" => -> { get terms_path },
      "legal" => -> { get legal_path },
      "help centre" => -> { get help_path },
      "help article" => -> { get help_article_path("find-your-way-around") },
      "sign in" => -> { get new_user_session_path },
      "request form" => -> { get public_request_path("oakline") },
      "client document" => -> { get client_link_path(@link.token) },
      # The sweep's own sent quote and invoice, by name, so the same records render every run.
      "client quote" => -> { get client_link_path(as_business(@business) { Quote.find_by!(title: "Spring cleanup", status: "sent").client_link! }.token) },
      "client invoice" => -> { get client_link_path(as_business(@business) { Invoice.joins(:job).find_by!(jobs: { title: "Window cleaning" }).client_link! }.token) },
      "client style guide" => -> { get styleguide_client_path },
      "account" => -> { sign_in users(:one); get edit_user_registration_path },
      "operator: businesses" => -> { sign_in_operator(users(:one)); get ops_businesses_path },
      "operator: a business" => -> { sign_in_operator(users(:one)); get ops_business_path(@business) }
    }
  end

  test "the operator console, marketing site and client pages keep their kit classes, with no staff scope or shell" do
    StaffPages.build(@business, users(:one)) # a sent quote and invoice to open as the client does
    reset!
    seen = surfaces.to_h do |name, visit|
      instance_exec(&visit)
      assert_response :success, name
      html = Nokogiri::HTML5(response.body)
      assert_nil html.at_css(".staff"), "#{name} has .staff"
      classes = html.css("body, body [class]").flat_map { _1["class"].to_s.split }.uniq
      shell = classes.select { ".#{_1}".match?(/\A#{STAFF_ONLY}\z/) }
      assert_empty shell, "#{name} uses staff-shell classes, which the restyle changed"
      [ name, (classes & self.class.kit_classes.to_a).sort ]
    end
    if ENV["RECORD"] == "markup"
      MARKUP.write(JSON.pretty_generate(seen) + "\n")
      skip "recorded #{MARKUP.relative_path_from(Rails.root)}"
    end

    before = JSON.parse(MARKUP.read)
    assert_equal before.keys.sort, seen.keys.sort
    changed = before.filter_map do |name, classes|
      now = seen.fetch(name)
      "#{name}: added #{(now - classes).inspect}, removed #{(classes - now).inspect}" unless now == classes
    end
    assert_empty changed, "kit classes changed:\n#{changed.join("\n")}"
  end
end
