# 0037. Texts to clients go from the business's own phone

- **Status:** Accepted
- **Date:** 2027-01-01
- **Specs:** NTF-09
- **Supersedes:** [0036](0036-text-messages-through-our-own-gateway.md)

## Context

0036 sent texts for every business through the owner's own router and mobile line. Before any business used
it, we learned that US carriers treat texts from a business's software to its clients as business messaging,
whatever the rate, and expect each business to be registered with its own brand and number. A mobile line
can't be registered. Its texts can be filtered while the router still says sent, so 0036 was wrong that we'd
always be told. Meanwhile, many small businesses have only a phone number for a client, and they need
something that works on the first day with nothing to set up.

## Options considered

1. **Keep the router.** Almost free, but texts can vanish silently, and a block would stop every business.
2. **A registered provider, with each business registered by us.** Automatic texts and replies in Shadetree.
   About $20 once and a few dollars a month for each business that texts, the business's tax details, and a
   wait for approval.
3. **The business's own phone.** Shadetree writes the text and opens the phone's messages app; a person taps
   Send. Free, and clients see a number they know. Nothing goes out by itself.

## Decision

Option 3, on every plan (owner, 2027-01-01). The gateway, Messages and their data are removed; the code is in
the history, from #802 to #809. Texts Shadetree sends by itself would need option 2, and are on hold (#810).

## Consequences

- A text nobody sends doesn't go out, and we know only that it was opened, never that it was sent.
- Replies stay on the phone that sent the text.
- The mobile app can build on this. An app can open a text too, but an iPhone still asks for the tap.
- Consent and STOP are between the client and the business. "Don't text" on a client stops us offering.
- **Cost:** nothing.
