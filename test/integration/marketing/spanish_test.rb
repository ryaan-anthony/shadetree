require "test_helper"

# PLT-24 (#604), phase 1: the marketing site in Spanish under /es, with the same slugs; hreflang
# on every translated page; a language switch in the header to the same page in the other
# language; no redirect by browser language; signing up from /es saves Spanish.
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
      assert_select "[role=group][aria-label=Idioma] a[aria-current=page][href=?]", spanish, text: "Español", minimum: 1
      assert_select "[role=group][aria-label=Idioma] a[lang=en][href=?]", english, text: "English", minimum: 1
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
      assert_select "[role=group][aria-label=Language] a[aria-current=page][href=?]", english, text: "English", minimum: 1
      assert_select "[role=group][aria-label=Language] a[lang=es][href=?]", spanish, text: "Español", minimum: 1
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
    assert_select "li", /\d+ clientes al mes/
  end

  # #615: the plans, their rows and the trial-first calls to action, in both languages.
  def with_trial(days)
    settings = Rails.configuration.x.billing
    before = [ settings.trial_days, settings.trial_plan ]
    settings.trial_days, settings.trial_plan = days, "pro"
    yield
  ensure
    settings.trial_days, settings.trial_plan = before
  end

  test "the Spanish pricing page shows the plans, their rows, the FAQ and the trial-first calls to action" do
    with_trial(14) do
      get "/es/pricing"
      assert_match(/cuántos clientes atiendes al mes/, css_select("meta[name=description]").first["content"])
      assert_select "p", /Los planes de pago dependen de cuántos clientes atiendes al mes/
      assert_select "#plan-pro #recommended-badge", "Recomendado"
      assert_select "#plan-free a", "Empieza gratis (incluye una prueba de 14 días del plan Pro)"
      assert_select "#plan-pro a", "Prueba el plan Pro gratis por 14 días"
      assert_select "#plan-business a", "Empieza con una prueba del plan Pro"
      assert_select "#main-cta a", "Empieza tu prueba de 14 días del plan Pro"
      assert_select "#main-cta", /Sin tarjeta. Después, sigue en el plan Free o elige un plan.*Sin contratos, cancela cuando quieras · Exporta tus datos cuando quieras/m
      assert_select "#payback", "Con un trabajo extra al mes, el plan Pro se paga solo."
      assert_select "#plan-free", /10 clientes al mes.*2 miembros del equipo.*1 GB para fotos y archivos adjuntos/m
      assert_select "#plan-pro", /Para un equipo con mucho trabajo.*Clientes ilimitados.*5 miembros del equipo.*50 GB para fotos y archivos adjuntos.*Automatizaciones, hasta 10 activas/m
      assert_select "#plan-business", /Personas y sucursales ilimitadas.*150 GB para fotos y archivos adjuntos.*Sucursales ilimitadas/m
      assert_select "header a[href='/es/users/sign_up']", "Prueba Pro gratis" # the full wording doesn't fit the Spanish header
      assert_select "li", "Recordatorios de visitas y aviso de “Voy en camino”"
      assert_select "#faq ~ div details summary", text: /¿Qué cuenta como un cliente atendido\?/
      assert_select "#faq ~ div details summary", text: /¿Cuánto espacio hay para fotos y archivos\?/
      assert_select "#faq ~ div details p", text: /1 GB en el plan Free, 50 GB en el plan Pro y 150 GB en el plan Business/
      assert_select "#faq ~ div details p", text: /El trabajo ya acordado, como programar una cotización aprobada/
      assert_select "p", /nunca cuentan para el almacenamiento.*30 días de anticipación/m
      assert_select "main", text: /cotizaciones al mes|Starter|Unlimited|Recommended|trial/, count: 0

      get "/pricing"
      assert_select "#plan-pro #recommended-badge", "Recommended"
      assert_select "#plan-pro", /Automations, up to 10 active/
      assert_select "#faq ~ div details p", text: /1 GB on Free, 50 GB on Pro,? and 150 GB on Business/
      assert_select "#main-cta a", "Start your 14-day Pro trial"
    end
  end

  # #616: what happens after the trial, built from the plans, in both languages.
  test "the question on the trial's end is in Spanish on /es, built from the plans, and absent without a trial" do
    with_trial(14) do
      get "/es/pricing"
      assert_select "#faq ~ div details summary", text: /¿Qué pasa después de la prueba de 14 días\?/
      answer = css_select("#faq ~ div details").find { _1.text.include?("después de la prueba") }.at("p").text
      assert_includes answer, "Si no has elegido un plan, tu negocio pasa al plan Free automáticamente. Nunca diste una tarjeta, así que no se cobra nada."
      assert_includes answer, "Comparado con el plan Pro: clientes atendidos al mes, de sin límite a 10; miembros del equipo, de 5 a 2; " \
                              "fotos y archivos adjuntos, de 50 GB a 1 GB; se desactivan plantillas de mensajes editables, automatizaciones y roles personalizados; " \
                              "y vuelve a aparecer “Powered by Shadetree”."
      assert_includes answer, "No se borra nada"
      assert_includes answer, "(consulta “¿Cobran por persona?”)"
      assert_includes answer, "Puedes elegir un plan cuando quieras"
      assert_no_match(/turns? off|from \d|unlimited/, answer)

      get "/pricing"
      assert_select "#faq ~ div details summary", text: /What happens after the 14-day trial\?/
      assert_select "#faq ~ div details p", text: /Compared with Pro: clients served a month from unlimited to 10; team members from 5 to 2;.*\(see “Do you charge per person\?”\)/

      plans(:free).update!(limits: plans(:free).limits.merge("team_members" => 3))
      get "/es/pricing"
      assert_select "#faq ~ div details p", text: /miembros del equipo, de 5 a 3/
    end

    with_trial(0) do
      get "/es/pricing"
      assert_select "#faq ~ div details summary", text: /después de la prueba/, count: 0
    end
  end

  test "every Spanish page leads with the trial, and says Empieza gratis when there's none" do
    with_trial(14) do
      { "/es" => "Empieza tu prueba de 14 días del plan Pro", "/es/features" => "Empieza tu prueba de 14 días del plan Pro",
        "/es/about" => "Empieza tu prueba de 14 días del plan Pro" }.each do |path, cta|
        get path
        assert_select "main a[href='/es/users/sign_up'], main button", text: cta, minimum: 1
        assert_select "main", /Sin tarjeta. Después, sigue en el plan Free o elige un plan./ unless path == "/es/about"
      end
      get "/es"
      assert_select "main", /Sin contratos, cancela cuando quieras. Exporta tus datos cuando quieras./
      assert_select "main", /Los planes cambian según cuántos clientes atiendes al mes/
      assert_select "main", /Con los clientes que ya atendiste sigues trabajando/
      get "/es/users/sign_up"
      assert_select "p", "Empieza tu prueba de 14 días del plan Pro. Sin tarjeta. Después, sigue en el plan Free o elige un plan."
      get "/users/sign_up"
      assert_select "p", "Start your 14-day Pro trial. No card needed. Keep Free after, or pick a plan."
    end

    with_trial(0) do
      %w[/es /es/features /es/pricing /es/about].each do |path|
        get path
        assert_select "a[href='/es/users/sign_up']", text: "Empieza gratis", minimum: 1
        assert_select "a, button", text: /prueba/i, count: 0
      end
      get "/es/pricing"
      assert_select "#main-cta", /Sin tarjeta\./
      assert_select "p", /Todas las cuentas empiezan en el plan Free/
      get "/es/users/sign_up"
      assert_select "p", "Empieza gratis. Sin tarjeta."
    end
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
