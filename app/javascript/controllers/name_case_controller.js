import { Controller } from "@hotwired/stimulus"

// #486: a gentle note when a business or client name is typed in ALL CAPS or all lowercase
// ("MARGE HILL", "greenline lawn"). Names stay exactly as typed (it's the owner's brand, and
// some are meant that way), so this only says clients will see it like this. Shown when the
// field is left, and hidden again as soon as the name is fixed; "OK" hides it, and it stays
// hidden for that field until the page reloads. The field is described by the note only while
// it shows, so a screen reader doesn't read a hidden note on every focus.
export default class extends Controller {
  static targets = ["input", "box", "message"]

  check() {
    if (this.dismissed) return
    const kind = this.kindOf(this.inputTarget.value)
    if (kind) {
      this.messageTarget.textContent = kind === "upper" ? "This name is all in capitals." : "This name is all in small letters."
      if (this.boxTarget.hidden) this.show()
    } else if (!this.boxTarget.hidden) {
      this.hide()
    }
  }

  // While typing, only a note already showing is updated (or hidden once the name is fixed).
  recheck() {
    if (!this.boxTarget.hidden) this.check()
  }

  dismiss() {
    this.dismissed = true
    this.hide()
    this.inputTarget.focus()
  }

  show() {
    this.boxTarget.hidden = false
    this.describe(true)
    this.announce(`${this.messageTarget.textContent} Clients will see it exactly like this.`)
  }

  hide() {
    this.boxTarget.hidden = true
    this.describe(false)
    this.announce("")
  }

  // Adds or removes the note's id in the field's aria-describedby, keeping the field's own ids.
  describe(on) {
    const ids = (this.inputTarget.getAttribute("aria-describedby") || "").split(/\s+/).filter((id) => id && id !== this.boxTarget.id)
    if (on) ids.push(this.boxTarget.id)
    if (ids.length) this.inputTarget.setAttribute("aria-describedby", ids.join(" "))
    else this.inputTarget.removeAttribute("aria-describedby")
  }

  // Only names with at least two letters that are cased at all (not "123", "4U" or Chinese).
  kindOf(value) {
    const letters = value.replace(/[^\p{L}]/gu, "")
    if (letters.length < 2 || letters.toUpperCase() === letters.toLowerCase()) return null
    if (letters === letters.toUpperCase()) return "upper"
    if (letters === letters.toLowerCase()) return "lower"
    return null
  }

  // Through the page's lasting live region (a region that appears already full isn't read).
  // Cleared when the note hides, so its words don't stay in a region kept across visits.
  announce(text) {
    const announcer = document.getElementById("announcer")
    if (!announcer) return
    clearTimeout(this.announceTimer)
    announcer.textContent = ""
    if (text) this.announceTimer = setTimeout(() => { announcer.textContent = text }, 50)
  }
}
