# PLT-24 (#604): the language of a page comes from its address, never from the browser. English
# is unprefixed; the marketing pages listed in LocaleHelper::PAGES also answer under /es with the
# same slugs (config/routes.rb). Links on a Spanish page keep the /es by themselves: Rails reuses
# the current page's :locale for any route in the same scope, and routes outside it (help, legal,
# sign in) get no prefix and no ?locale=. Every other page (the staff app, client links, help,
# legal) renders in English in phase 1.
module LocaleFromPath
  extend ActiveSupport::Concern

  included do
    around_action :use_locale_from_path
  end

  private

  # Only the route's own segment counts, not ?locale= in a query string.
  def locale_from_path
    locale = request.path_parameters[:locale].to_s
    I18n.available_locales.map(&:to_s).include?(locale) ? locale.to_sym : I18n.default_locale
  end

  def use_locale_from_path(&) = I18n.with_locale(locale_from_path, &)
end
