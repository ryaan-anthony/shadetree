---
title: Build a quote
summary: Add your services and prices, discounts and tax, a message and photos, and check it as your client will see it.
category: quotes
topics: [quote_builder]
reviewed: 2026-12-21
screenshots:
  - name: quote-builder
    path: /admin/quotes/:quote/edit
    quote: Spring cleanup
---

A quote is saved as you build it and stays a draft until you send it. Your client sees nothing
until then, so take your time.

## Start a quote

1. Open **Quotes** and press **New quote**. (From a request, press **Create quote** instead:
   see [Take a request and turn it into a quote](take-requests).)
2. Under **Client**, choose them from your recent clients, or search by name, phone, email or
   address.
3. Press **Start quote**.
4. If the client has more than one property, choose the one this quote is for under
   **Property**. The quote can't be sent until you do.

## Add what you're doing

![The quote builder: choose the client, add items with Add a service, check the totals, then press Send quote](quote-builder)

1. Give it a **Title** if you like, such as "Spring cleanup". It's shown at the top of the quote.
2. Check **Valid until**. After that date your client can't approve it without asking you. The
   starting length comes from your settings.
   If your client gave you a purchase order or reference number, type it in **PO / reference**.
   They see it on the quote, and its jobs and invoices start with it.
3. Under **Items**, use **Add a service** to pick from your
   [services and prices](add-services-and-prices). The name, description and price come across,
   and you can change any of them on this quote. A service marked **Billed as used** shows as
   **As used** at its price each and adds nothing to the total: a job bills what it uses.
4. For something you don't keep as a service, press **Add a line** and type it in
   **Item or service**. Every line needs a name before the quote can be sent. To say what's
   included, press **Add a description** under the line's name. Your client sees it.
5. Set **Qty**, **Unit** and **Price** for each line. Use **Discount** on a line for money off
   that line, as a percent or an amount.
6. Uncheck **Taxed** on any line that shouldn't have tax.

Use the arrows beside a line to move it up or down, and the bin to remove it.

**Unit** is what you count, like hour, visit or sq ft. Leave it blank for a single item.
**Price** is for one unit: 2 hours at $40 comes to $80.

Type prices with a dot for cents, like 12.50. A comma before the cents, like 12,50, isn't
saved: it could be 1,250 with a digit missing. Commas for thousands, like 1,250.00, are fine.

**Qty** keeps up to 4 decimal places. A longer one is rounded, and the line says so, like
"Rounded to 0.6667". A quantity smaller than 0.0001 isn't saved.

A price over $1,000,000 or a quantity over 100,000 is usually a typo, so the quote asks
"Is $2,000,000.00 right?" before saving it. If it is, check **Yes, that's right** under the line.
The same goes for invoices, the items on a job and your service prices.

## Discounts and tax on the whole quote

Under **Totals**:

- **Quote discount** takes a percent or an amount off the whole quote. An amount can't take off
  more than the subtotal.
- **Tax** lists your tax rates. Check the ones that apply to this quote. Your client's tax
  exemption and your default rates are already applied.

## Work that repeats

For work done again and again, like weekly mowing, check **Repeat this work** in the **Repeat** card
and set how often. Price the quote for one visit. See [Repeat work on a schedule](repeat-work).

## Add a message, terms and photos

- **Message to client** appears at the top of the quote, like "Thanks for having us out." It
  also starts the email when you send the quote.
- **Terms** start from your settings. Change them here for this quote only.
- **Internal notes** are for your team. They're never shown to the client.
- **Attachments** adds photos or PDFs your client can see with the quote.

## Check it, then send it

- The word **Saved** at the top tells you your changes are kept.
- **Preview as client** opens the quote exactly as your client will see it, with **Approve** and
  **Decline** shown but off. A bar at the top takes you **Back to the quote**, or on to **Send quote**.
- The **···** menu has **Download PDF**, and **Delete draft** if you don't need it.

When it's ready, press **Send quote**. See
[Send a quote, and what your client sees](send-a-quote).
