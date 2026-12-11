require "application_system_test_case"

# PLT-24 (#604): the Spanish marketing site in a browser: the language switch is in sight on a
# phone and on a desktop, the "Ver en español" offer shows only to Spanish browsers and stays
# dismissed, and the sign-up page's live help speaks Spanish.
class SpanishMarketingTest < ApplicationSystemTestCase
  include AxeHelpers

  teardown { page.current_window.resize_to(1400, 1400) } # the browser is shared: later tests expect desktop width

  test "the switch is in sight at 360 px and on a desktop, and goes to the same page in the other language" do
    page.current_window.resize_to(360, 740)
    visit pricing_path
    click_on "Español"
    assert_current_path "/es/pricing"
    assert_selector "h1", text: "Gratis hasta que se pague solo."
    assert_selector "[role=group] a", text: "English", visible: true # the switch now names only the other language
    assert_operator evaluate_script("document.documentElement.scrollWidth"), :<=, evaluate_script("window.innerWidth"), "nothing spills past the screen"

    page.current_window.resize_to(1024, 768) # lg: the switch joins the header's row, the longest in Spanish
    assert_selector "header a", text: "English", visible: true
    assert_operator evaluate_script("document.documentElement.scrollWidth"), :<=, evaluate_script("window.innerWidth"), "the Spanish header fits at 1024 px"

    page.current_window.resize_to(1400, 1400)
    within("header") { click_on "English" }
    assert_current_path "/pricing"
    assert_selector "header [role=group] a", text: "Español"
    assert_no_selector "header [role=group] a", text: "English"
  end

  test "Spanish browsers are offered the Spanish page, never sent there, and a dismissal is remembered" do
    visit pricing_path
    assert_no_selector "[data-controller=language-hint]", visible: true
    # As a browser set to Spanish would say (CDP's script runs before the page's own, outside its CSP).
    script = page.driver.browser.execute_cdp("Page.addScriptToEvaluateOnNewDocument",
                                             source: "Object.defineProperty(navigator, 'languages', { get: () => ['es-MX', 'es', 'en'] })")
    begin
      visit pricing_path
      assert_current_path "/pricing"
      assert_selector "html[lang=en]"
      within("[data-controller=language-hint]") do
        assert_link "Ver en español", href: "/es/pricing"
        click_on "Cerrar"
      end
      assert_no_selector "[data-controller=language-hint]", visible: true
      visit root_path
      assert_selector "[data-controller=language-hint]", visible: :hidden
      assert_no_selector "[data-controller=language-hint]", visible: true
    ensure
      page.driver.browser.execute_cdp("Page.removeScriptToEvaluateOnNewDocument", identifier: script["identifier"])
    end
  end

  test "the Spanish sign-up page's live help is in Spanish" do
    visit "/es/users/sign_up"
    fill_in "Contraseña", with: "corta"
    assert_text "Faltan 5 caracteres"
    fill_in "Contraseña", with: "casi larg"
    assert_text "Falta 1 carácter"
    fill_in "Contraseña", with: "una frase bastante larga"
    assert_selector "[data-password-strength-target=status]", text: "La contraseña ya es lo bastante larga.", visible: :all
    fill_in "Correo electrónico de tu negocio", with: "ana@gmial.com"
    find_field("Nombre").click
    assert_selector "#email-suggestion", text: "¿Quisiste decir ana@gmail.com?"
    click_on "Usar ana@gmail.com"
    assert_field "Correo electrónico de tu negocio", with: "ana@gmail.com"
  end

  test "the Spanish pages pass axe, wide and on a phone" do
    pages = [ "/es", "/es/features", "/es/pricing", "/es/about", "/es/contact", "/es/users/sign_up" ]
    assert_accessible(*pages)
    page.current_window.resize_to(360, 740)
    assert_accessible(*pages, "/pricing")
  end
end
