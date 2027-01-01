# 0036. Text messages through our own gateway first, a registered provider later

- **Status:** Withdrawn 2027-01-01, before any business used it
- **Date:** 2026-12-30
- **Specs:** NTF-06, NTF-07 and NTF-08 (built, then removed); NTF-09 now covers texts from the business's own phone

## Context

Clients of small service businesses read texts sooner than email. US carriers expect businesses that text
from software to register the business and what it sends, through a provider that charges per text and per
month. Nobody uses the feature yet, so that cost and paperwork come before we know it's wanted.

The owner has a cellular router in the homelab with an ordinary mobile line. It sends texts through an API
and posts incoming ones to a webhook.

## Options considered

1. **A registered provider now.** Reliable, delivery receipts, a number per business. Cost and
   registration before the first user.
2. **Our own gateway for good.** Almost free. A mobile line is made for one person's use: its carrier can
   filter, limit or cut it off, there are no delivery receipts, and every business shares one number.
3. **Our own gateway first, a provider when use picks up.**

## Decision

Option 3 (owner, 2026-12-30). Features talk to one small interface (send a text; a text arrived), never to
the router. Staging and production can each have their own
router and line, or share one, one at a time, with a switch in the console (owner, 2026-12-31). Sending is paced well under what one
person could type, and every notice that matters also has an email.

**Withdrawn, 2027-01-01 (owner).** Carriers treat texts from a business's software to its clients as business
messaging whatever the rate, and expect each business to be registered with its own brand and number. A mobile
line can't be registered, and its texts can be filtered while the router still says sent. So texts go from the
business's own phone instead (NTF-09), and the gateway, Messages and their data are removed. Texts Shadetree
sends would need a registered provider ([#810](https://github.com/ryaan-anthony/shadetree/issues/810)). The
code is in the history, from #802 to #809.

## Consequences

What we expected when this was accepted:

- All businesses share a number until the move: a client of two sees both in one conversation, and STOP
  covers every business.
- Texts can stop without warning if the carrier limits the line. If it refuses them, the console shows it and
  an alert goes out. If it filters them, nothing tells us: the router still says sent. So anything that matters
  goes by email as well, not only when a text fails. Nothing we say promises delivery.
- The app's servers must reach their router, and the router the app, on the private network only.
- Moving later: the clients' consent records carry over. The number may not, so clients are told once.
- **Cost:** two small monthly line fees. With a provider, roughly a cent or two a text plus a monthly fee.
