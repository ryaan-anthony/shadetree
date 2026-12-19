require "test_helper"

class ComponentsHelperTest < ActionView::TestCase
  test "button_classes composes variant and sizes" do
    assert_equal "btn btn-primary", button_classes
    assert_equal "btn btn-destructive-solid btn-sm btn-icon", button_classes(:destructive_solid, :sm, :icon)
    assert_equal "btn btn-secondary w-full", button_classes(:secondary, extra: "w-full")
  end

  test "button_classes rejects unknown variants and sizes" do
    assert_raises(ArgumentError) { button_classes(:fancy) }
    assert_raises(ArgumentError) { button_classes(:ghost) } # PLT-14: now :tertiary
    assert_raises(ArgumentError) { button_classes(:link) }  # the inline text link isn't a button (.text-action)
    assert_raises(ArgumentError) { button_classes(:primary, :xl) }
  end

  # PLT-14: the six variants are the four ranks, the destructive dialog's confirm and the client
  # pages' brand button.
  test "the kit has six button variants" do
    assert_equal %i[primary secondary tertiary destructive destructive_solid brand], BUTTON_VARIANTS
  end

  # PLT-14: views, layouts and scripts ask the kit for button classes (button_classes,
  # f.submit_button) instead of writing them, so a rank can't drift. The kit itself is exempt.
  test "no view, layout, helper or script writes kit button classes by hand" do
    kit = %w[app/helpers/components_helper.rb app/assets/tailwind/components.css].map { Rails.root.join(_1).to_s }
    files = Dir[Rails.root.join("app/{views,helpers,form_builders,components,javascript}/**/*.{erb,rb,js}")] - kit
    offenders = files.flat_map do |file|
      File.readlines(file).each_with_index.filter_map do |line, index|
        "#{Pathname(file).relative_path_from(Rails.root)}:#{index + 1}: #{line.strip}" if line.match?(/(?<![\w-])btn(?:-[a-z]+)*(?![\w-])/)
      end
    end
    assert_empty offenders, "Use button_classes (or f.submit_button variant:/size:) instead:\n#{offenders.join("\n")}"
  end

  test "badge renders a tone and optional dot" do
    assert_dom_equal '<span class="badge badge-success">Paid</span>', badge("Paid", tone: :success)
    assert_dom_equal '<span class="badge badge-plain">Draft</span>', badge("Draft", dot: false)
    assert_raises(ArgumentError) { badge("x", tone: :pink) }
  end

  test "empty state shows title, text and actions" do
    render inline: <<~ERB
      <%= empty_state title: "No clients yet", text: "Add one.", icon: "users" do %><a href="/new">Add client</a><% end %>
    ERB
    assert_select ".empty .empty-title", "No clients yet"
    assert_select ".empty .empty-text", "Add one."
    assert_select ".empty a[href='/new']"
    assert_select ".empty .empty-icon svg"
  end

  test "card renders a header only when given a title or actions" do
    render inline: '<%= card(title: "Client") { "Body" } %><%= card { "Plain" } %>'
    assert_select ".card", 2
    assert_select ".card-head", 1
    assert_select ".card-title", "Client"
  end

  test "pagination summarises the range and disables the ends" do
    controller.request = ActionDispatch::TestRequest.create("PATH_INFO" => "/styleguide", "QUERY_STRING" => "q=oak")
    controller.request.path_parameters = { controller: "styleguide", action: "show" }
    render inline: "<%= pagination(page: 1, per_page: 20, total_count: 45) %>"
    assert_select ".pagination p", /1–20.*of.*45/m
    assert_select "span[aria-disabled='true']", text: /Previous/
    assert_select "a[rel='next'][href*='page=2'][href*='q=oak']"
  end

  test "PLT-26: pagination on one page keeps the summary and drops Previous and Next" do
    controller.request = ActionDispatch::TestRequest.create("PATH_INFO" => "/styleguide")
    controller.request.path_parameters = { controller: "styleguide", action: "show" }
    render inline: "<%= pagination(page: 1, per_page: 20, total_count: 6, hide_links_on_one_page: true) %>"
    assert_select ".pagination p", /1–6.*of.*6/m
    assert_select ".pagination-links", 0
  end

  test "PLT-26: by default (the operator console) a one-page list keeps Previous and Next" do
    controller.request = ActionDispatch::TestRequest.create("PATH_INFO" => "/styleguide")
    controller.request.path_parameters = { controller: "styleguide", action: "show" }
    render inline: "<%= pagination(page: 1, per_page: 20, total_count: 6) %>"
    assert_select ".pagination-links span[aria-disabled='true']", 2
  end

  test "flash tones map notice and alert" do
    assert_equal :success, flash_tone(:notice)
    assert_equal :danger, flash_tone("alert")
    assert_equal :info, flash_tone(:other)
  end

  test "ACC-09: a member without a photo gets initials; with one, the photo, decorative beside their name" do
    member = business_users(:one)
    assert_dom_equal '<span class="avatar avatar-md" title="John Doe" aria-hidden="true">JD</span>', member_avatar(member, size: :md)
    assert_dom_equal '<span class="avatar" title="John Doe" role="img" aria-label="John Doe">JD</span>', member_avatar(member, decorative: false)

    member.update!(photo: Rack::Test::UploadedFile.new(file_fixture("face.jpg"), "image/jpeg"))
    html = Nokogiri::HTML.fragment(member_avatar(member, decorative: false, size: :lg)).at("img")
    assert_equal [ "John Doe", "avatar object-cover avatar-lg" ], [ html["alt"], html["class"] ]
    assert_match %r{/rails/active_storage/representations/}, html["src"]
    assert_equal "", Nokogiri::HTML.fragment(member_avatar(member)).at("img")["alt"]

    member.photo = Rack::Test::UploadedFile.new(file_fixture("face.jpg"), "image/jpeg") # chosen, not saved
    assert_not member.photo_saved?
    assert_dom_equal '<span class="avatar" title="John Doe" aria-hidden="true">JD</span>', member_avatar(member)
  end

  test "avatar shows up to two initials" do
    assert_dom_equal '<span class="avatar" title="Maria del Lopez">MD</span>', avatar("Maria del Lopez")
  end

  test "avatar initials skip emoji and symbols (SH-058)" do
    assert_equal "SR", Nokogiri::HTML.fragment(avatar("🌿Sam Rivera")).text
    assert_equal "SR", Nokogiri::HTML.fragment(avatar("Sam 👍 Rivera")).text
    assert_equal "ÉO", Nokogiri::HTML.fragment(avatar("élodie (O'Brien)")).text
    assert_equal "", Nokogiri::HTML.fragment(avatar("🌿")).text
    assert_equal "PC", Nokogiri::HTML.fragment(avatar("1️⃣ Pizza Co")).text
    assert_equal "12", Nokogiri::HTML.fragment(avatar("1st 2nd")).text
  end
end
