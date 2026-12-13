require "test_helper"

# PLT-24 (#604), phase 1: the marketing site in Spanish under /es, with the same slugs (sign-in and
# "Forgot password?" too since the review of 2026-12-12); hreflang (es-US) on every translated page; a language switch in the header naming only the other language and
# going to the same page in it; no redirect by browser language; signing up from /es saves Spanish.
class MarketingSpanishTest < ActionDispatch::IntegrationTest
  PAGES = { "/" => "/es", "/features" => "/es/features", "/pricing" => "/es/pricing", "/about" => "/es/about",
            "/contact" => "/es/contact", "/users/sign_up" => "/es/users/sign_up", "/users/sign_in" => "/es/users/sign_in" }.freeze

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
      assert_select "link[rel=alternate][hreflang=es-US][href=?]", "http://example.com#{spanish}"
      assert_select "link[rel=alternate][hreflang=x-default][href=?]", "http://example.com#{english}"
      assert_select "a[hreflang=en][href=?]", english, text: "English", minimum: 1
      assert_select "a[hreflang]", { text: "Español", count: 0 }, "the switch names only the other language"
      assert_select "[data-controller=language-hint]", false, "Spanish pages don't offer Spanish"
      assert_no_match(/translation[ _-]missing/i, response.body)
      assert_select "link[rel=canonical][href=?]", "http://example.com#{spanish}" if css_select("link[rel=canonical]").any?
    end
  end

  test "every English page is marked English, links its Spanish twin, and quietly offers it" do
    PAGES.each do |english, spanish|
      get english
      assert_select "html[lang=en]"
      assert_select "link[rel=alternate][hreflang=es-US][href=?]", "http://example.com#{spanish}"
      assert_select "a[hreflang=es][href=?]", spanish, text: "Español", minimum: 1
      assert_select "a[hreflang]", { text: "English", count: 0 }, "the switch names only the other language"
      assert_select "header span[aria-hidden=true].w-px", 1 # the line between the switch and "Sign in"
      assert_select "[data-controller=language-hint][hidden] a[href=?]", spanish, text: "Ver en español"
    end
  end

  test "links on a Spanish page stay in Spanish; pages only in English say so and keep no prefix" do
    get "/es/pricing"
    assert_select "header a[href='/es/features']", text: "Funciones"
    assert_select "header a[href='/es/users/sign_up']", text: "Empieza gratis"
    assert_select "footer a[href='/terms?lang=es']", text: "Términos (en inglés)"
    assert_select "footer a[href='/help']", text: "Ayuda (en inglés)"
    assert_select "footer a[href='/privacy?lang=es']", text: "Privacidad (en inglés)" # legal stays English (owner, 2026-12-12); the page says English controls
    assert_select "header a[href='/es/users/sign_in']", text: "Iniciar sesión", minimum: 1
    assert_select "footer a[href='/es/users/sign_in']", text: "Iniciar sesión"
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
      assert_select "#plan-free h2", "Gratis"
      assert_select "#plan-free a", "Empieza gratis" # the trial note sits under it (review of 2026-12-12)
      assert_select "#plan-free a + p", "Incluye una prueba de 14 días del plan Pro."
      assert_select "#plan-pro a", "Prueba el plan Pro gratis por 14 días"
      assert_select "#plan-pro a + p", false
      assert_select "#plan-pro li", "Todo lo del plan Gratis"
      assert_select "#plan-business a", "Prueba Pro gratis"
      assert_select "#main-cta a", "Prueba el plan Pro gratis por 14 días"
      assert_select "#main-cta", /Sin tarjeta. Al terminar, sigue en el plan Gratis o elige un plan de pago.*Sin costos de activación, cancela cuando quieras · Exporta tus datos en cualquier momento/m
      assert_select "#payback", "Con un trabajo extra al mes, el plan Pro se paga solo."
      assert_select "#plan-free", /10 clientes al mes.*2 miembros del equipo.*1 GB para fotos y archivos adjuntos/m
      assert_select "#plan-pro", /Para equipos con mucho trabajo.*Clientes ilimitados.*5 miembros del equipo.*50 GB para fotos y archivos adjuntos.*Automatizaciones, hasta 10 activas/m
      assert_select "#plan-business", /Miembros del equipo y sucursales ilimitados.*150 GB para fotos y archivos adjuntos.*Sucursales ilimitadas/m
      assert_select "header a[href='/es/users/sign_up']", "Prueba Pro gratis" # the full wording doesn't fit the Spanish header
      assert_select "li", "Recordatorios de visitas y aviso de “Voy en camino”"
      assert_select "#faq ~ div details summary", text: /¿Qué cuenta como un cliente atendido\?/
      assert_select "#faq ~ div details summary", text: /¿Cuánto espacio hay para fotos y archivos\?/
      assert_select "#faq ~ div details p", text: /1 GB en el plan Gratis, 50 GB en el plan Pro y 150 GB en el plan Business/
      assert_select "#faq ~ div details li", text: "El trabajo ya acordado sigue adelante, como agendar una cotización aprobada o facturar un trabajo."
      assert_select "#faq ~ div details li", text: /Lo único que espera es empezar algo con un cliente nuevo/
      assert_select "p", /nunca cuentan para el almacenamiento.*la cerramos 30 días después/m
      assert_select "p", /Settings → Plan \(Configuración → Plan\)/
      assert_select "main", text: /cotizaciones al mes|Starter|Unlimited|Recommended|trial|plan Free/, count: 0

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
      details = css_select("#faq ~ div details").find { _1.text.include?("después de la prueba") }
      answer = details.text.squish
      # Short bullets (review of 2026-12-12), built from the plans.
      assert_equal [ "Si no has elegido un plan, tu negocio pasa automáticamente al plan Gratis. Como nunca registraste una tarjeta, no se te cobra nada.",
                     "Lo que cambia frente al plan Pro:", "No se borra nada:", "Puedes elegir un plan antes o después de que termine la prueba." ],
                   details.css("p").map(&:text)
      assert_equal [ "Clientes atendidos al mes: 10 (durante la prueba: sin límite)", "Miembros del equipo: 2 (durante la prueba: 5)",
                     "Fotos y archivos adjuntos: 1 GB (durante la prueba: 50 GB)",
                     "Se desactivan: plantillas de mensajes editables, automatizaciones y roles personalizados",
                     "Vuelve a aparecer “Powered by Shadetree”" ], details.css("ul").first.css("li").map(&:text)
      assert_includes answer, "Si tu equipo es más grande, se ajusta al tamaño del plan Gratis (consulta “¿Cobran por persona?”)."
      assert_no_match(/turns? off|from \d|unlimited|de sin límite|haya espacio/, answer)

      get "/pricing"
      assert_select "#faq ~ div details summary", text: /What happens after the 14-day trial\?/
      assert_select "#faq ~ div details p", text: /Compared with Pro: clients served a month from unlimited to 10; team members from 5 to 2;.*\(see “Do you charge per person\?”\)/

      plans(:free).update!(limits: plans(:free).limits.merge("team_members" => 3))
      get "/es/pricing"
      assert_select "#faq ~ div details li", text: "Miembros del equipo: 3 (durante la prueba: 5)"
    end

    with_trial(0) do
      get "/es/pricing"
      assert_select "#faq ~ div details summary", text: /después de la prueba/, count: 0
    end
  end

  test "every Spanish page leads with the trial, and says Empieza gratis when there's none" do
    with_trial(14) do
      %w[/es /es/features /es/about].each do |path|
        get path
        assert_select "main a[href='/es/users/sign_up'], main button", text: "Prueba el plan Pro gratis por 14 días", minimum: 1
        assert_select "main", /Sin tarjeta. Al terminar, sigue en el plan Gratis o elige un plan de pago./ unless path == "/es/about"
      end
      get "/es"
      assert_select "main", /Sin costos de activación, cancela cuando quieras. Exporta tus datos en cualquier momento./
      assert_select "main", /Los planes cambian según cuántos clientes atiendes al mes/
      assert_select "main", /Con los clientes que ya atendiste sigues trabajando/
      get "/es/users/sign_up"
      assert_select "p", "Prueba el plan Pro gratis por 14 días. Sin tarjeta. Al terminar, sigue en el plan Gratis o elige un plan de pago."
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
      assert_select "p", /Todas las cuentas empiezan en el plan Gratis/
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
    get "/es/legal" # the legal pages are English only: their Spanish addresses go to them
    assert_redirected_to "/legal?lang=es"
  end

  test "pages only in English switch to the Spanish home page" do
    get help_path
    assert_select "a[hreflang=es][href='/es']", minimum: 1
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
    assert_select "#english-for-now[lang=es]", /Por ahora, la app y los correos que reciben tus clientes están en inglés/,
                  "#648: the first app screen says so, in Spanish"

    post admin_business_path, params: { business: { name: "Jardines Ana", industry: "landscaping" } }
    assert_equal "es", Business.find_by!(name: "Jardines Ana").locale
  end

  test "signing up in English leaves the person following their business, which is English" do
    sign_up(user_registration_path)
    user = User.find_by!(email: "ana@example.com")
    assert_nil user.locale
    follow_redirect!
    assert_select "#english-for-now", false, "#648: nothing to disclose in English"
    post admin_business_path, params: { business: { name: "Ana's Lawns", industry: "landscaping" } }
    assert_equal "en", Business.find_by!(name: "Ana's Lawns").locale
  end

  test "the Spanish sign-up says the app and client emails are in English for now, and the English one doesn't" do
    get "/es/users/sign_up"
    assert_select "#english-for-now", /Por ahora, la app y los correos que reciben tus clientes están en inglés\. Pronto también estarán en español\./
    get "/users/sign_up"
    assert_select "#english-for-now", false
  end

  test "a failed Spanish sign-up comes back in Spanish, posting to /es" do
    sign_up("/es/users", terms_of_service: "0", first_name: "")
    assert_response :unprocessable_content
    assert_select "html[lang=es]"
    assert_select "form[action='/es/users']"
    assert_select ".banner-danger", /Hay 2 cosas que corregir/
    assert_select ".error-text", /Acepta los términos/
    assert_select "a[hreflang=en][href='/users/sign_up']", minimum: 1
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
    assert_select "a[hreflang=en][href='/contact/sent']", minimum: 1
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

  # Review of 2026-12-12: "Iniciar sesión" from /es lands on a Spanish sign-in, and a wrong password
  # comes back in Spanish; the app it leads to stays English, and so does its welcome.
  test "sign-in and Forgot password are in Spanish under /es, and a failed try stays Spanish" do
    get "/es/users/sign_in"
    assert_response :success
    assert_select "html[lang=es]"
    assert_select "h1", "Inicia sesión en Shadetree"
    assert_select "form[action='/es/users/sign_in'] label", "Correo electrónico"
    assert_select "a[href='/es/users/password/new']", "¿Olvidaste tu contraseña?"
    assert_select "a[href='/es/users/sign_up']", "Crea tu cuenta"
    assert_select "a[href='/users/unlock/new']", "Pide un enlace para desbloquearla (en inglés)"
    assert_select "a[lang=es]", false, "no offer of Spanish sign-up on the Spanish page"
    assert_includes css_select("form[action='/es/users/sign_in'] [type=submit]").map { _1["value"].presence || _1.text.squish }, "Iniciar sesión"
    assert_no_match(/Sign in|Forgot|Keep me/, css_select("main").text)

    post "/es/users/sign_in", params: { user: { email: users(:one).email, password: "wrong password" } }
    assert_select "html[lang=es]"
    assert_select "form[action='/es/users/sign_in']"
    assert_includes response.body, "Correo electrónico o contraseña incorrectos."

    get "/es/users/password/new"
    assert_select "html[lang=es]"
    assert_select "h1", "Restablece tu contraseña"
    assert_select "form[action='/es/users/password']"
    assert_select "a[href='/es/users/sign_in']", "Iniciar sesión"
    post "/es/users/password", params: { user: { email: users(:one).email } }
    assert_redirected_to "/es/users/password/sent"
    follow_redirect!
    assert_select "html[lang=es]"
    assert_select "h1", "Revisa tu correo"
    assert_includes response.body, "le enviamos un enlace para elegir una nueva contraseña (en inglés)"
  end

  test "signing in from /es goes on to the English app, with an English notice" do
    user = users(:one)
    post "/es/users/sign_in", params: { user: { email: user.email, password: "password123" } }
    assert_response :redirect
    assert_equal "Signed in successfully.", flash[:notice]
  end

  test "English sign-in, the reset page and sign-out keep their addresses" do
    get "/users/sign_in"
    assert_select "h1", "Sign in to Shadetree"
    assert_select "form[action='/users/sign_in']"
    assert_select "a[href='/users/password/new']", "Forgot password?"
    get "/users/password/new"
    assert_select "h1", "Reset your password"
    assert_select "form[action='/users/password']"
    assert_equal "/users/password/edit", edit_user_password_path
    assert_equal "/users/sign_out", destroy_user_session_path
  end

  # Review of 2026-12-12: a Spanish link preview, and the hidden spam-trap field's label.
  test "Spanish pages share a Spanish picture and label the hidden field in Spanish" do
    get "/es/contact"
    assert_match %r{/assets/marketing/share\.es-\w+\.jpg\z}, css_select("meta[property='og:image']").first["content"]
    assert_select "label[for=form_guard_website]", "Deja este campo vacío"
    get "/contact"
    assert_match %r{/assets/marketing/share-\w+\.jpg\z}, css_select("meta[property='og:image']").first["content"]
    assert_select "label[for=form_guard_website]", "Leave this empty"
  end

  test "Spanish times read a. m. and p. m." do
    time = Time.zone.parse("2026-11-17 15:04")
    assert_equal "3:04 p. m.", I18n.l(time, format: :time, locale: :es)
    assert_equal "3:04 PM", I18n.l(time, format: :time, locale: :en)
  end

  test "a Google sign-in that didn't finish goes back to the sign-in page in the language it started from" do
    with_google_sign_in do
      OmniAuth.config.mock_auth[:google_oauth2] = :access_denied
      logger, OmniAuth.config.logger = OmniAuth.config.logger, Logger.new(nil)
      post user_google_oauth2_omniauth_authorize_path, headers: { "Referer" => "http://www.example.com/es/users/sign_in" }
      follow_redirect! while response.redirect? && response.location.include?("/users/auth/")
      assert_redirected_to "/es/users/sign_in"
      assert_match "no terminó", flash[:alert]

      post user_google_oauth2_omniauth_authorize_path, headers: { "Referer" => "http://www.example.com/users/sign_in" }
      follow_redirect! while response.redirect? && response.location.include?("/users/auth/")
      assert_redirected_to "/users/sign_in"
      assert_match "didn't finish", flash[:alert]
    ensure
      OmniAuth.config.logger = logger
    end
  end

  test "robots.txt treats the Spanish sign-in and sign-up like the English ones" do
    get "/robots.txt"
    %w[/users/sign_in /users/sign_up /es/users/sign_in /es/users/sign_up].each { assert_includes response.body, "Allow: #{_1}\n" }
    assert_includes response.body, "Disallow: /es/users/\n"
  end

  test "the Spanish home page's structured data calls Free Gratis" do
    get "/es"
    offers = JSON.parse(css_select("script[type='application/ld+json']").first.text).last["offers"]
    assert_includes offers.map { _1["name"] }, "Gratis"
    get "/"
    offers = JSON.parse(css_select("script[type='application/ld+json']").first.text).last["offers"]
    assert_includes offers.map { _1["name"] }, "Free"
  end
end
