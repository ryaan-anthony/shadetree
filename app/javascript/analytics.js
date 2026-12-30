// MKT-04: page views, with our own Plausible. Only a page that opts in has the tag below, with the
// script's address: public marketing pages and sign-up, in production.
//
// Turbo keeps scripts running from page to page, and left to itself Plausible's counts every address
// change: someone going from the pricing page into the staff app would have client and quote addresses
// sent from there on. So we send each page view once the new page is in place, and anything from a page
// without the tag is dropped (which also stops Plausible timing the page before it).
const tag = () => document.querySelector("meta[name='analytics-script']")
let state = "off"

function load(src) {
  state = "loading"
  window.plausible = window.plausible || function () { (window.plausible.q = window.plausible.q || []).push(arguments) }
  window.plausible.o = { autoCapturePageviews: false, logging: false, transformRequest: (event) => (tag() ? event : null) }
  const script = document.createElement("script")
  script.src = src
  script.async = true
  script.onload = () => { state = "on"; window.plausible("pageview") }
  document.head.append(script)
}

document.addEventListener("turbo:load", () => {
  if (state === "on") window.plausible("pageview")
  else if (state === "off" && tag()) load(tag().content)
})
