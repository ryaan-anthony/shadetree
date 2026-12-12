# PLT-24 (#604): the marketing site's languages. A page in PAGES exists in every language
# (English at /pricing, Spanish at /es/pricing); it gets hreflang links, and the header's language
# switch goes to the same page in the other language. On any other page that uses the marketing
# layout (sign in, help, legal) the switch's other language goes to that language's home page.
module LocaleHelper
  # "controller#action" => the action whose address it has in the other language (a form
  # shown again after a failed send is the form's own page).
  PAGES = {
    "home#index" => "index", "features#index" => "index", "pricing#index" => "index", "about#index" => "index",
    "contact#index" => "index", "contact#create" => "index", "contact#sent" => "sent",
    "users/registrations#new" => "new", "users/registrations#create" => "new",
    # Review of 2026-12-12: sign-in and "Forgot password?" (a failed try shows the form again).
    "users/sessions#new" => "new", "users/sessions#create" => "new",
    "users/passwords#new" => "new", "users/passwords#create" => "new"
  }.freeze

  # What each language is called in itself, for the switch.
  NAMES = { en: "English", es: "Español" }.freeze

  # Open Graph's names for them (Facebook's list: es_LA is Latin American Spanish; it has no
  # es_US, so es_LA stays for the US Spanish audience).
  OG_LOCALES = { en: "en_US", es: "es_LA" }.freeze

  # hreflang's names (owner, 2026-12-12: the Spanish site is for US businesses, so es-US).
  HREFLANGS = { en: "en", es: "es-US" }.freeze

  def og_locale(locale = I18n.locale) = OG_LOCALES.fetch(locale.to_sym)

  def localized_page? = PAGES.key?("#{controller_path}##{action_name}")

  # The address of this page in another language, or that language's home page.
  # The languages the switch offers: every one but the page's own (one, while there are two).
  def other_locales = I18n.available_locales - [ I18n.locale ]

  def page_in(locale)
    locale = locale.to_sym
    segment = locale == I18n.default_locale ? nil : locale
    return root_path(locale: segment) unless localized_page?

    url_for(controller: "/#{controller_path}", action: PAGES.fetch("#{controller_path}##{action_name}"), locale: segment, only_path: true)
  end

  # <link rel="alternate" hreflang> for every language, plus x-default (English).
  # Only on pages search engines may index (not the contact form's "sent" page).
  def hreflang_links
    return unless localized_page? && meta_index?

    links = I18n.available_locales.map { |locale| tag.link(rel: "alternate", hreflang: HREFLANGS.fetch(locale), href: "#{public_base_url}#{page_in(locale)}") }
    links << tag.link(rel: "alternate", hreflang: "x-default", href: "#{public_base_url}#{page_in(I18n.default_locale)}")
    safe_join(links, "\n")
  end
end
