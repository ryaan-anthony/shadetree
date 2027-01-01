// MKT-04: tells our own server which public page was opened, and nothing else; it passes that on to our
// Plausible (PageViewsController), which visitors' browsers can't reach. Only a page that opts in has the
// tag below: public marketing pages and sign-up, in production.
//
// Turbo moves between pages without loading them again, so this looks each time a page is in place.
const CAMPAIGN = /^(utm_\w+|ref|source)$/ // the only parts of an address's query Plausible reports
let page = null // the page in place: on Back, the address changes before the page does
let counted = null

// Sign-up's address can hold an email, and the page before this one can be a client's private link,
// so neither leaves the browser.
function view() {
  const url = new URL(location.href)
  for (const key of [...url.searchParams.keys()]) if (!CAMPAIGN.test(key)) url.searchParams.delete(key)
  const from = document.referrer && new URL(document.referrer).origin !== location.origin ? new URL(document.referrer).origin : null
  return { path: url.pathname + url.search, referrer: from }
}

// A tab opened in the background counts when it's looked at; a link within the page doesn't.
function count() {
  if (document.visibilityState === "hidden") return document.addEventListener("visibilitychange", count, { once: true })

  const tag = document.querySelector("meta[name='page-views']")
  if (!tag) counted = null // coming back to the last page from here is a new view
  if (!tag || location.pathname !== page || page === counted) return

  counted = page
  fetch(tag.content, { method: "POST", keepalive: true, headers: { "Content-Type": "application/json" }, body: JSON.stringify(view()) }).catch(() => {})
}

document.addEventListener("turbo:load", () => {
  page = location.pathname
  count()
})
