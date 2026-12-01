---
id: QTE-02
title: Quote PDF
domain: quotes
milestone: M2
depends_on: [QTE-01, CAT-02]
---
# QTE-02 · Quote PDF

> Requirements: [05-quotes](../../plans/05-quotes.md) R19

## Summary

Many clients still print, forward or file quotes. Every quote renders as a clean, branded PDF
that matches the web view, can be attached to emails, and is downloadable by staff and clients.
The approach should be reusable for invoices (PAY-02).

## User stories

- As an owner, I want a professional PDF with my logo so that I look as established as larger
  competitors.
- As a property manager client, I want to download and file the quote for my records.

## Acceptance criteria

- [x] A quote PDF includes: business branding and contact details, client and property, quote
      number, dates (issued, expiry), title, message, line items (name, description, quantity,
      unit, unit price, line total), discounts, tax per rate, total, terms, and approval status
      (and signer/date once approved). *Signer and date: QTE-05's approved-PDF criterion.*
- [x] Layout is legible on US Letter and A4, paginates long quotes cleanly (repeated header,
      no split rows) and handles long descriptions.
- [x] Staff can download the PDF from the quote; clients can from the client page (QTE-03).
- [x] The PDF for a sent revision is stable: re-downloading shows the same content.
- [x] Generation happens without blocking the web request for long documents, or is fast
      enough (< 2 s p95) to be inline — decision recorded.
- [x] The rendering approach is shared so invoices can reuse it with minimal work.
- [x] Visual regression or content tests guard the layout.

## Decisions

- **Rendering:** `PdfRenderer` prints self-contained HTML (`PdfDocument` inlines styles, font,
  logo) in headless Chrome with no network and scripts off, one render per process at a time.
  Letter or A4 by country.
- **Fonts:** a PDF can draw only the fonts in the image: Liberation (Latin), Noto CJK (about
  91 MB installed), Noto core for Arabic, Hebrew, Indic, Thai and the other major scripts (about
  44 MB installed) and Noto colour emoji (about 11 MB installed). The PDF stylesheet falls back
  from Public Sans to Noto Sans, then the rest, emoji last. Deploy CI renders emoji and Arabic,
  Hebrew, Devanagari and Thai text in the image and fails on any empty box
  (`script/ci/pdf_glyphs`); a model test does the same where the fonts are installed. Colour
  emoji plus the broad Noto set, per #489 (owner, 2026-12-01).
- **Background:** a render takes about 2 s, so a sent quote's PDF is made by `QuotePdfJob` when
  its status changes and stored (`HasPdf`); a stored PDF is served in under 0.1 s. Drafts render
  inline, for staff only.
- **Stability:** the stored file is kept until the quote, its status, or the client or property it
  names changes (or `PDF_VERSION` is bumped); letterhead edits, links and expiry don't change it.
  A `PDF_VERSION` bump redraws a stored sent or approved PDF the next time it is used, with the
  business's current letterhead; superseded revisions and copies already emailed stay as they were.
- **Pagination:** rows stay whole, except long descriptions (over 400 characters). **Date:** the
  sent date (QTE-04); a draft shows the prepared date.
- **No QR code:** it would carry one link's token into a file that outlives the link.
- **Invoices (PAY-02):** include `HasPdf`, add its two columns, a template, and `SendsPdf`.

## Out of scope

- Custom PDF templates per business (backlog). Attachments merged into the PDF.

## Open questions

- ~~PDF generation approach and memory budget~~: ADR 0010; about 150 MB while rendering.
