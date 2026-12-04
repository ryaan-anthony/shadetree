import { Controller } from "@hotwired/stimulus"

// PLT-24 (#604): shows the "Ver en español" bar when the browser's first language is the one it
// offers, unless it was dismissed in this browser before. It never redirects.
const KEY = "language-hint-dismissed"
export default class extends Controller {
  static values = { language: String }

  connect() {
    const first = (navigator.languages?.[0] || navigator.language || "").toLowerCase()
    if (first.split("-")[0] === this.languageValue && !this.dismissed()) this.element.hidden = false
  }

  dismiss() {
    try { localStorage.setItem(KEY, this.languageValue) } catch { /* private mode: it just comes back */ }
    this.element.hidden = true
  }

  dismissed() {
    try { return localStorage.getItem(KEY) === this.languageValue } catch { return false }
  }
}
