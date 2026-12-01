import { Controller } from "@hotwired/stimulus"

// Sign-up's "Did you mean …?" (#485): a mail domain one or two keystrokes from a common one
// (gmial.com, yahooo.com, gmail.con) gets a suggestion under the field, before the account is
// made. The person can take it or keep what they typed. The first "Create account" with an
// unanswered suggestion only shows it; pressing again keeps the address as typed.
const DOMAINS = [
  "gmail.com", "yahoo.com", "hotmail.com", "outlook.com", "icloud.com", "aol.com", "comcast.net",
  "live.com", "msn.com", "me.com", "mac.com", "att.net", "verizon.net", "sbcglobal.net",
  "bellsouth.net", "charter.net", "cox.net", "ymail.com", "rocketmail.com", "protonmail.com",
  "proton.me", "gmx.com", "mail.com", "yahoo.ca", "hotmail.ca", "yahoo.co.uk", "hotmail.co.uk"
]

export default class extends Controller {
  static targets = ["input", "box", "suggestion"]

  check() {
    const suggestion = this.suggestionFor(this.inputTarget.value)
    this.suggested = suggestion
    if (suggestion && suggestion !== this.kept) {
      this.suggestionTarget.textContent = suggestion
      this.boxTarget.hidden = false
    } else {
      this.boxTarget.hidden = true
    }
    return suggestion && suggestion !== this.kept
  }

  accept() {
    this.inputTarget.value = this.suggested
    this.boxTarget.hidden = true
    this.inputTarget.focus()
  }

  keep() {
    this.kept = this.suggested
    this.boxTarget.hidden = true
    this.inputTarget.focus()
  }

  // On submit: an unanswered suggestion is shown once instead of sending the form.
  guard(event) {
    if (!this.check() || this.shownOnSubmit === this.suggested) return
    event.preventDefault()
    this.shownOnSubmit = this.suggested
    this.boxTarget.querySelector("button")?.focus()
  }

  suggestionFor(email) {
    const at = email.trim().lastIndexOf("@")
    if (at < 1) return null
    const local = email.trim().slice(0, at)
    const domain = email.trim().slice(at + 1).toLowerCase()
    if (domain.length < 3 || DOMAINS.includes(domain)) return null
    const allowed = domain.length >= 10 ? 2 : 1
    let best = null
    let bestDistance = allowed + 1
    for (const candidate of DOMAINS) {
      const distance = this.distance(domain, candidate)
      if (distance < bestDistance) [best, bestDistance] = [candidate, distance]
    }
    return best && `${local}@${best}`
  }

  // Edits (insert, delete, change, or swap two neighbours) between two strings.
  distance(a, b) {
    const d = Array.from({ length: a.length + 1 }, (_, i) => [i, ...Array(b.length).fill(0)])
    for (let j = 1; j <= b.length; j++) d[0][j] = j
    for (let i = 1; i <= a.length; i++) {
      for (let j = 1; j <= b.length; j++) {
        const cost = a[i - 1] === b[j - 1] ? 0 : 1
        d[i][j] = Math.min(d[i - 1][j] + 1, d[i][j - 1] + 1, d[i - 1][j - 1] + cost)
        if (i > 1 && j > 1 && a[i - 1] === b[j - 2] && a[i - 2] === b[j - 1]) d[i][j] = Math.min(d[i][j], d[i - 2][j - 2] + 1)
      }
    }
    return d[a.length][b.length]
  }
}
