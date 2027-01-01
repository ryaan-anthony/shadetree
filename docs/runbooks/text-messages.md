# Text messages (NTF-06, ADR 0036)

Texts go out and come in through a cellular router we run (RutOS). The app signs in to its API to send
and to read its inbox, and the router posts each new text to `/inbound/texts`. Operators see how it's
going under **Texts** in the console.

## Set up the router

Menu names are from a TRB140 and can differ between versions. A router serves one environment at a time: the app
reads its whole inbox and empties it, and forwarding has one address. To share one, see *One router* below.

1. **A user for the app.** System → Administration → Access control: a new group with both actions on
   **Allow**, and *Services → Mobile Utilities → Messages → Send Messages* and *→ Read Messages* under both
   write and read access (the app deletes what it has stored). Nothing else, so remove "All pages". Then a user
   in it, not the admin user. It can't look up the modem's id then, so set `SMS_GATEWAY_MODEM`.
2. **Set its time zone to UTC**, with time sync on. Its texts carry no time zone, and a STOP and a START are
   told apart by when they were sent.
3. **Turn off every SMS utility** (rules that reboot or reconfigure the router by text). Anyone can text
   the number, and sender numbers can be faked.
4. **Its certificate's fingerprint.** The router signs its own certificate, so the app checks this instead,
   before it sends the password. From a machine that reaches the router:

   ```sh
   openssl s_client -connect <router>:443 </dev/null 2>/dev/null | openssl x509 -noout -fingerprint -sha256
   ```

   It changes if the router is reset or its certificate is replaced: sending stops, an alert goes out, and
   the new one has to be set.
5. **Incoming texts.** Services → Mobile Utilities → SMS Gateway → SMS Forwarding → *SMS Forwarding to
   HTTP*:

   | Setting | Value |
   | --- | --- |
   | Method | `POST` |
   | URL | `https://<the app server's own address>/inbound/texts` |
   | Number value name | `sender` |
   | Message value name | `message` |
   | Extra data pair 1 | `secret` = `SMS_WEBHOOK_SECRET`'s value |
   | HTTPS verification | Ignore (the server has a Cloudflare origin certificate, which routers don't know) |
   | Don't save received message | Off, so the app can read what it missed |

   Use the server's own name (`ORIGIN_HOST`), which the router has to be able to look up: a bare IP address and
   the public address both answer "not found". So does everything while texts are off.
6. **Firewall.** The app server reaches the router on 443, and the router reaches the app server on 443.
   Nothing else needs to reach the router, and it needs nothing else. It sends everything over cellular unless
   told otherwise: add a static route to the app server's network, and a *Custom redirect* under Network → DNS for
   the internal domain (with *Rebind protection* off, or it drops private addresses).

## One router for both

Texts have a switch in the console, under **Texts**. It's off in production until someone turns it on, and on in
staging. While it's off the app leaves the router alone, so both can have its settings. To move from staging to
production:

1. Turn texts off in staging's console, and wait a minute for a check under way to finish.
2. Delete the test texts left in the router's inbox.
3. Change the forwarding address to production's app server (and the `secret`, if theirs differs).
4. Turn texts on in production's console.
5. Remove `SMS_GATEWAY_URL` from staging and deploy it. A rebuilt staging database would start with texts on,
   and empty production's inbox.

Never move it back to test on staging once clients use it: their STOPs would go to staging.

## Settings

Set these in the GitHub environment (staging or production). Texts are off until the first four are there.

| Name | Kind | What it is |
| --- | --- | --- |
| `SMS_GATEWAY_URL` | var | `https://<router>` |
| `SMS_GATEWAY_FINGERPRINT` | var | From step 4, as printed |
| `SMS_GATEWAY_USERNAME`, `SMS_GATEWAY_PASSWORD` | secret | The app's user, from step 1 |
| `SMS_WEBHOOK_SECRET` | secret | 32 characters or more: `openssl rand -hex 32`. Its own value in each environment, unless they share a router |
| `SMS_ALLOWLIST` | secret (deploy logs are public) | Outside production, the only numbers that get texts, separated by commas. Empty means nobody |
| `SMS_GATEWAY_MODEM` | var, optional | The modem's id, such as `1-1`; the first one otherwise, or `1-1` when the user can't look it up |

## Check it

1. **Texts** in the console says **Working** (or **Off**: turn it on), and "Last reached" is a few minutes ago at most.
2. Text the number from a phone no business has texted. It shows under **Quarantine** within seconds. If it
   takes about three minutes, the webhook isn't getting through and the inbox check found it.
3. Send one from the server, to a phone on the approved list:
   `TextMessage.queue!(business: Business.find_by!(uid: "…"), to: "…", kind: TextMessage::TEST, body: "Hello from Shadetree")`
4. Reply `STOP`: one answer comes back, and step 3 now says `not_sent`, `stopped`. Reply `START` to undo it.

On the device, also check: whether it posts a text again when the first try fails (it would be stored twice),
how a long text, one with accents and one with an `&` arrive, how its inbox writes dates (they must be
readable, or a missed START is ignored), and how many texts its inbox holds.

## When something's wrong

| You see | What it means |
| --- | --- |
| Alert: *Text gateway can't be reached*, or *Texts aren't going out* | Three tries in a row failed, at reading its inbox or at sending. `http_403` when sending: the user may read but not send. `sign_in_401` or `sign_in_403`: the user or password. `ssl_error`: the fingerprint. `open_timeout`: the network, or the router is off |
| Alert: *Text gateway refuses texts* | Three in a row were refused. Check the SIM: out of credit, or blocked by the carrier. Pause sending in the console while you look |
| "It may not have gone out" | The router didn't answer after it was handed the text. It isn't sent again, on purpose |
| Texts waiting, none going | Sending is paused, or the day's limit is reached |
| Something under **Whose is it?** | Two businesses texted that number within three days, or one said "Not for us" (it says which). Pick the one it's for |

**Switches.** *Turn text messages off* stops all of it: what's waiting isn't sent, businesses can only read
past conversations, and replies and STOPs stay on the router unread. *Pause sending for everyone* only holds what's queued for up to a day; replies still arrive. One
business's switch is on its page: its queued texts aren't sent.

**Limits.** 10 a minute and 800 a day for all businesses. They keep the line from sending like a machine, but
don't make it safe: carriers judge what's sent and to how many people too, and can filter a line at any volume.
A filtered text still shows as sent. Keep this line to staging, don't raise the limits to fit more clients, and
if someone says they aren't getting texts, believe them over the console ([#810](https://github.com/ryaan-anthony/shadetree/issues/810)).
