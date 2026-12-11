require "test_helper"

# PLT-24 (#604), phase 1: the marketing site in Spanish under /es, with the same slugs; hreflang
# on every translated page; a language switch in the header naming only the other language and
# going to the same page in it; no redirect by browser language; signing up from /es saves Spanish.
class MarketingSpanishTest < ActionDispatch::IntegrationTest
  PAGES = { "/" => "/es", "/features" => "/es/features", "/pricing" => "/es/pricing", "/about" => "/es/about",
            "/contact" => "/es/contact", "/users/sign_up" => "/es/users/sign_up" }.freeze

  def sign_up(path, **overrides)
    post path, params: { user: { first_name: "Ana", last_name: "Silva", email: "ana@example.com",
                                 password: "long enough phrase", terms_of_service: "1" }.merge(overrides), **form_guard_params("sign-up") }
  end

  test "every Spanish page says it's Spanish, links both languages, and has a switch to its English twin" do
    PAGES.each do |english, spanish|
      get spanish
      assert_response :success, spanish
      assert_select "html[lang=es]"
      assert_select "link[rel=alternate][hreflang=en][href=?]", "http://example.com#{english}"
      assert_select "link[rel=alternate][hreflang=es][href=?]", "http://example.com#{spanish}"
      assert_select "link[rel=alternate][hreflang=x-default][href=?]", "http://example.com#{english}"
      assert_select "[role=group][aria-label=Idioma] a[lang=en][href=?]", english, text: "English", minimum: 1
      assert_select "[role=group][aria-label=Idioma] a", { text: "Español", count: 0 }, "the switch names only the other language"
      assert_select "[data-controller=language-hint]", false, "Spanish pages don't offer Spanish"
      assert_no_match(/translation[ _-]missing/i, response.body)
      assert_select "link[rel=canonical][href=?]", "http://example.com#{spanish}" if css_select("link[rel=canonical]").any?
    end
  end

  test "every English page is marked English, links its Spanish twin, and quietly offers it" do
    PAGES.each do |english, spanish|
      get english
      assert_select "html[lang=en]"
      assert_select "link[rel=alternate][hreflang=es][href=?]", "http://example.com#{spanish}"
      assert_select "[role=group][aria-label=Language] a[lang=es][href=?]", spanish, text: "Español", minimum: 1
      assert_select "[role=group][aria-label=Language] a", { text: "English", count: 0 }, "the switch names only the other language"
      assert_select "[data-controller=language-hint][hidden] a[href=?]", spanish, text: "Ver en español"
    end
  end

  test "links on a Spanish page stay in Spanish; pages only in English say so and keep no prefix" do
    get "/es/pricing"
    assert_select "header a[href='/es/features']", text: "Funciones"
    assert_select "header a[href='/es/users/sign_up']", text: "Empieza gratis"
    assert_select "footer a[href='/terms']", text: "Términos (en inglés)"
    assert_select "footer a[href='/help']", text: "Ayuda (en inglés)"
    assert_select "a[href*='locale=']", false, "no ?locale= on links outside the Spanish site"
    assert_select "h1", "Gratis hasta que se pague solo."
    assert_select "li", /\d+ cotizaciones al mes/
  end

  test "the language comes from the address only: no redirect by browser language, and ?locale= is ignored" do
    get "/pricing", headers: { "Accept-Language" => "es-MX,es;q=0.9" }
    assert_response :success
    assert_select "html[lang=en]"
    get "/pricing?locale=es"
    assert_select "html[lang=en]"
    get "/es/legal"
    assert_response :not_found
  end

  test "pages only in English switch to the Spanish home page" do
    get help_path
    assert_select "[role=group][aria-label=Language] a[lang=es][href='/es']", minimum: 1
    assert_select "link[rel=alternate][hreflang]", false
  end

  test "the Spanish contact form answers in Spanish" do
    post "/es/contact", params: { contact_message: { name: "", email: "ana@example.com", body: "" }, **form_guard_params("contact") }
    assert_response :unprocessable_content
    assert_select "html[lang=es]"
    assert_select ".error-text", /Escribe tu nombre/
    assert_select "select#contact_message_industry option", /Jardinería/
  end

  test "signing up from /es saves Spanish for the person and the business they set up; the app stays English" do
    sign_up("/es/users")
    user = User.find_by!(email: "ana@example.com")
    assert_equal "es", user.locale
    assert_redirected_to new_admin_business_path
    follow_redirect!
    assert_select "html[lang=en]", { count: 1 }, "the staff app is English until phase 2"
    assert_includes response.body, "Welcome! You have signed up successfully.", "and so is its welcome"

    post admin_business_path, params: { business: { name: "Jardines Ana", industry: "landscaping" } }
    assert_equal "es", Business.find_by!(name: "Jardines Ana").locale
  end

  test "signing up in English leaves the person following their business, which is English" do
    sign_up(user_registration_path)
    user = User.find_by!(email: "ana@example.com")
    assert_nil user.locale
    post admin_business_path, params: { business: { name: "Ana's Lawns", industry: "landscaping" } }
    assert_equal "en", Business.find_by!(name: "Ana's Lawns").locale
  end

  test "a failed Spanish sign-up comes back in Spanish, posting to /es" do
    sign_up("/es/users", terms_of_service: "0", first_name: "")
    assert_response :unprocessable_content
    assert_select "html[lang=es]"
    assert_select "form[action='/es/users']"
    assert_select ".banner-danger", /Hay 2 cosas que corregir/
    assert_select ".error-text", /Acepta los términos/
    assert_select "[role=group][aria-label=Idioma] a[lang=en][href='/users/sign_up']", minimum: 1
  end

  test "only supported languages can be saved" do
    user = users(:one)
    user.locale = "fr"
    assert_not user.valid?
    business = businesses(:one)
    business.locale = "fr"
    assert_not business.valid?
    assert_raises(ActiveRecord::StatementInvalid) { business.update_column(:locale, "fr") }
  end

  test "link previews name their language, and the other one on translated pages" do
    get "/es/pricing"
    assert_select "meta[property='og:locale'][content=es_LA]"
    assert_select "meta[property='og:locale:alternate'][content=en_US]"
    get "/pricing"
    assert_select "meta[property='og:locale'][content=en_US]"
    assert_select "meta[property='og:locale:alternate'][content=es_LA]"
    get help_path
    assert_select "meta[property='og:locale:alternate']", false
  end

  test "pages kept out of search engines get no hreflang, but keep the switch" do
    get "/es/contact/sent"
    assert_select "html[lang=es]"
    assert_select "link[rel=alternate][hreflang]", false
    assert_select "[role=group][aria-label=Idioma] a[lang=en][href='/contact/sent']", minimum: 1
  end

  test "the English sign-in page keeps Spanish sign-up one tap away" do
    get new_user_session_path
    assert_select "a[lang=es][href='/es/users/sign_up']", "¿Nuevo? Crea tu cuenta en español"
  end

  test "words from data fall back to English rather than failing a Spanish page" do
    I18n.backend.store_translations(:es, industries: { landscaping: nil })
    I18n.with_locale(:es) do
      helper = Object.new.extend(MarketingHelper)
      assert_equal "Landscaping & lawn care", helper.industry_name(Industry.find("landscaping"))
    end
  ensure
    I18n.reload!
  end

  test "the sitemap lists the Spanish pages" do
    get "/sitemap.xml"
    %w[/es /es/features /es/pricing /es/about /es/contact].each { assert_includes response.body, "<loc>http://example.com#{_1}</loc>" }
  end
end
