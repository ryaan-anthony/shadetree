import { Controller } from "@hotwired/stimulus"

// NTF-09: on a phone, opens its messages app with the text just made, once. The button stays, for a phone
// that asks first or opens nothing. A computer shows a code to scan instead, so nothing opens by itself.
export default class extends Controller {
  static targets = ["link"]
  static values = { once: Boolean }

  connect() {
    if (!this.onceValue || document.documentElement.hasAttribute("data-turbo-preview")) return
    this.onceValue = false // also in Turbo's saved copy of the page: going back doesn't open it again
    if (window.matchMedia("(pointer: coarse)").matches) window.location.href = this.linkTarget.href
  }
}
