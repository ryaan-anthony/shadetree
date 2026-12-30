// MKT-04: page views, with our own Plausible, and nothing else (no clicks, downloads or forms). Only a
// page that opts in has the tag below, with the script's address: public marketing pages and sign-up,
// in production.
//
// Turbo keeps scripts running from page to page, and left to itself Plausible's counts every address
// change: someone going from the pricing page into the staff app would have client and quote addresses
// sent from there on. So we send each page view once the new page is in place, and drop anything from a
// page without the tag (which also stops Plausible timing the page before it).
const tag = () => document.querySelector("meta[name='analytics-script']")
const CAMPAIGN = /^(utm_\w+|ref|source)$/ // the only parts of an address's query Plausible reports
let state = "off"
let page = null // the page in place: on Back, the address changes before the page does
let counted = null

// Sent addresses carry no more than Plausible reports: sign-up's can hold an email, and the page
// before this one can be a client's private link.
function clean(event) {
  if (!tag() || location.pathname !== page) return null

  const url = new URL(event.u)
  for (const key of [...url.searchParams.keys()]) if (!CAMPAIGN.test(key)) url.searchParams.delete(key)
  url.hash = ""
  event.u = url.href
  if (event.r) event.r = new URL(event.r).origin === location.origin ? null : event.r
  return event
}

// A tab opened in the background counts when it's looked at; a link within the page doesn't.
function count() {
  if (document.visibilityState === "hidden") return document.addEventListener("visibilitychange", count, { once: true })
  if (state !== "on" || location.pathname !== page || page === counted) return

  counted = page
  window.plausible("pageview")
}

function load(src) {
  state = "loading"
  window.plausible = window.plausible || function () { (window.plausible.q = window.plausible.q || []).push(arguments) }
  window.plausible.o = { autoCapturePageviews: false, outboundLinks: false, fileDownloads: false, formSubmissions: false, logging: false, transformRequest: clean }
  const script = document.createElement("script")
  script.src = src
  script.async = true
  script.onload = () => { state = "on"; count() }
  document.head.append(script)
}

document.addEventListener("turbo:load", () => {
  page = location.pathname
  if (state === "off" && tag()) load(tag().content)
  else count()
})
