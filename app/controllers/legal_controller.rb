# MKT-03: Shadetree's legal and trust pages (LegalDocument), each with its effective date and
# change history; earlier versions stay readable.
class LegalController < ApplicationController
  public_page!
  layout "marketing"
  helper_method :spanish_reader?

  def index
    @documents = LegalDocument::ALL.values
  end

  def show
    @document = LegalDocument.find(params[:slug])
    # One address per page: /legal/terms and /legal/privacy go to /terms and /privacy.
    if params[:version].blank? && @document.short_path && request.path != @document.short_path
      return redirect_to(@document.short_path + (request.query_string.present? ? "?#{request.query_string}" : ""), status: :moved_permanently)
    end

    @version = params[:version] ? @document.version(params[:version]) : @document.current
    raise ActiveRecord::RecordNotFound unless @version
  end

  # PLT-24: /es/terms, /es/privacy, /es/legal and /es/legal/<slug> (the pages are only in English).
  def spanish
    slug = params[:slug].presence
    raise ActiveRecord::RecordNotFound if slug && !LegalDocument::ALL.key?(slug)

    path = slug ? LegalDocument.find(slug).short_path || legal_document_path(slug) : legal_path
    redirect_to "#{path}?lang=es", status: :moved_permanently
  end

  private

  # Someone reading in Spanish: sent from a Spanish page or one of the /es addresses above. They
  # see that the English version is the one that applies.
  def spanish_reader?
    return true if params[:lang] == "es"

    referer = URI.parse(request.referer.to_s) rescue nil
    referer&.host == request.host && referer.path.to_s.match?(%r{\A/es(/|\z)})
  end
end
