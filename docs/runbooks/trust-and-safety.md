# Trust and safety for client email (#580, #673)

Every business sends client email from the one domain all businesses share (ADR 0017), so one
business posing as a bank or a tech-support desk can get every business's email sent to spam.
This page is for operators: what the app does on its own, and what you decide on the console's
**Trust** page (`/ops/trust`).

## What the app refuses or changes on its own

- **Names and handles** that pass for a payment, bank, platform, tech-support or phone/cable brand
  are refused (`BrandBlocklist`; the list and how it matches are in the code, and CAT-01 has the
  decisions). The list is kept in a pull request, with a test of real trade names that must pass.
- **Business and location emails** can't be a Shadetree address, a listed brand's own domain or
  an address that passes for a brand. Phones need 7 to 15 digits, like a client's.
- **Confirming the business email** (owner, D3): a new business or location email is shown to
  clients and used as Reply-To only after someone at that address opens the link we email there
  and presses **Confirm this email**. The link works for 3 days, and only while that address is
  still the one saved. Until then clients see the owner's confirmed sign-in email. A business can
  have 5 links sent a day. The owner's own sign-in email needs no link.

- **New accounts' daily limit** (owner, D3): until a business is 14 days old or on a paid plan
  (active, past due or comped), it can email clients 20 times a day, in its own time zone. Every
  client email counts, not the owner's test email. One over the limit is held ("Goes out
  tomorrow"), not dropped: `ReleaseHeldEmailsJob` (hourly) sends it the next day, oldest first,
  within that day's limit. These don't show on the Trust page; nothing for you to do.
- **CCs**: at most 3 on any send, for every business.

## After the deploy that added email confirmation

Emails saved before it start unconfirmed. Run once (safe to run again):

```
bin/rails contact_emails:request_confirmation
```

It confirms owners' own addresses and sends a link to every other business and location email,
then prints how many of each.

## If someone asks

- "My clients see my personal email": the business email isn't confirmed yet. Ask them to open
  the link, or press **Send the link again** under **Business email** in Settings.
- "The link doesn't work": it's more than 3 days old, or the email was changed since. Same answer.
- "My email says Goes out tomorrow": a new account used its 20 emails today. It goes after their
  midnight. Comping a plan (Plan, trial and coupon card) lifts the limit at the next hourly run.
- Releasing a held business on the Trust page sends its held emails within its daily limit; the
  rest go the next day.
