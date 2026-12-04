import { Controller } from "@hotwired/stimulus"

// Sign-up's "Did you mean …?" (#485), before the account is made. A domain of 8 or more
// characters a keystroke or two from a common provider (gmial.com, hotmial.com, outlok.com,
// yaho.com) gets a suggestion; short providers (aol.com, me.com, cox.net) only for a typo in the
// ending with the same name (aol.cm), as short names are often real businesses (box.net, gmc.com).
// The person can take it or keep what they typed. "Create account" pressed as the suggestion
// first appears only shows it; pressed with it already showing, the address is kept. Whether it
// was showing is noted on the button's pointerdown, before the field's blur shows it (Enter in
// a field has no blur, so it's checked at submit).
const LONG = [
  "gmail.com", "yahoo.com", "hotmail.com", "outlook.com", "icloud.com", "comcast.net", "verizon.net",
  "sbcglobal.net", "bellsouth.net", "charter.net", "ymail.com", "rocketmail.com", "protonmail.com",
  "yahoo.co.uk", "hotmail.co.uk", "yahoo.ca", "hotmail.ca"
]
const SHORT = ["aol.com", "live.com", "msn.com", "me.com", "mac.com", "att.net", "cox.net", "gmx.com", "mail.com", "proton.me"]

export default class extends Controller {
  static targets = ["input", "box", "suggestion", "accept", "keep"]
  // PLT-24: the words, in the page's language (devise/registrations/new)
  static values = { use: { type: String, default: "Use %{email}" }, keep: { type: String, default: "Keep %{email}" },
                    question: { type: String, default: "Did you mean %{email}?" } }

  check() {
    const suggestion = this.suggestionFor(this.inputTarget.value)
    this.suggested = suggestion
    const show = Boolean(suggestion) && suggestion !== this.kept
    if (show && (this.boxTarget.hidden || this.suggestionTarget.textContent !== suggestion)) {
      this.suggestionTarget.textContent = suggestion
      this.acceptTarget.setAttribute("aria-label", this.useValue.replace("%{email}", suggestion))
      this.keepTarget.setAttribute("aria-label", this.keepValue.replace("%{email}", this.inputTarget.value.trim()))
      this.boxTarget.hidden = false
      this.announce(this.questionValue.replace("%{email}", suggestion))
    } else if (!show) {
      this.boxTarget.hidden = true
    }
    return show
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

  // pointerdown on "Create account": was the suggestion already there to see?
  press() {
    this.visibleOnPress = !this.boxTarget.hidden
  }

  // Typing after a press that didn't submit (say a required field was empty) starts afresh.
  forget() {
    this.visibleOnPress = undefined
  }

  // On submit: a suggestion the person hasn't had a chance to see is shown instead of sending.
  guard(event) {
    const seen = this.visibleOnPress ?? !this.boxTarget.hidden
    this.visibleOnPress = undefined
    if (!this.check() || seen) return
    event.preventDefault()
    this.acceptTarget.focus()
  }

  // Through the page's lasting live region (a region that appears already full isn't read).
  announce(text) {
    const announcer = document.getElementById("announcer")
    if (!announcer) return
    announcer.textContent = ""
    setTimeout(() => { announcer.textContent = text }, 50)
  }

  suggestionFor(email) {
    const value = email.trim()
    const at = value.lastIndexOf("@")
    if (at < 1) return null
    const local = value.slice(0, at)
    const domain = value.slice(at + 1).toLowerCase()
    if (LONG.includes(domain) || SHORT.includes(domain)) return null

    const short = SHORT.find((candidate) => this.sameNameOtherEnding(domain, candidate))
    if (short) return `${local}@${short}`
    if (domain.length < 8) return null

    const allowed = domain.length >= 10 ? 2 : 1
    let best = null
    let bestDistance = allowed + 1
    for (const candidate of LONG) {
      const distance = this.distance(domain, candidate)
      if (distance < bestDistance) [best, bestDistance] = [candidate, distance]
    }
    return best && `${local}@${best}`
  }

  // aol.cm, me.con: the provider's name exactly, with the ending one keystroke off.
  sameNameOtherEnding(domain, candidate) {
    const dot = candidate.indexOf(".")
    const name = candidate.slice(0, dot + 1)
    return domain.startsWith(name) && this.distance(domain.slice(name.length), candidate.slice(dot + 1)) === 1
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
