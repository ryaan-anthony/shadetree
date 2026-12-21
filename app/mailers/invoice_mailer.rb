# PAY-02: the invoice, emailed to the client with the sender's note, what's owed and when, a
# button to the invoice page and the PDF attached.
class InvoiceMailer < ClientMailer
  def sent
    @invoice = Invoice.find(params[:invoice_id])
    return preview_document(@invoice) if preview? # PLT-30
    subject = params[:subject].presence || self.class.default_subject(@invoice)
    # Revised or voided before it went out: never email unfinished edits or a void invoice.
    if @invoice.draft? || @invoice.void? || (params[:revision] && params[:revision] != @invoice.revision)
      return skip_changed_document(subject:, error: "The invoice changed before the email went out. Send it again.")
    end

    @link = ClientLink.find(params[:link_id])
    @link = @invoice.client_link! unless @link.usable? # revoked while the email waited
    @note = params[:message].to_s
    pdf = @invoice.current_pdf
    attachments[@invoice.pdf_filename] = { mime_type: "application/pdf", content: pdf.is_a?(ActiveStorage::Blob) ? pdf.download : pdf }
    client_mail subject:, cc: params[:cc].presence
  end

  # #582: a revision says it's an updated version.
  def self.default_subject(invoice) = "#{"Updated " if invoice.revision > 1}#{invoice.revision > 1 ? invoice.kind_label.downcase : invoice.kind_label} #{invoice.number} from #{invoice.details.business.name}#{": #{invoice.title}" if invoice.title}"
end
