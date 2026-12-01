import { Controller } from "@hotwired/stimulus"

// Copies a value (e.g. an invitation link), confirms on the button and to screen readers. Where
// the browser won't copy (no clipboard access, or it's refused), the value is shown, selected,
// to copy by hand (#520).
export default class extends Controller {
  static targets = ["source", "button"]

  connect() {
    this.status = document.createElement("span")
    this.status.className = "sr-only"
    this.status.setAttribute("role", "status")
    this.element.append(this.status)
  }

  disconnect() {
    this.status?.remove()
  }

  async copy() {
    const value = this.sourceTarget.value
    if (await this.write(value)) return this.confirm()
    this.reveal(value)
  }

  async write(value) {
    try {
      if (!navigator.clipboard?.writeText) throw new Error("no clipboard")
      await navigator.clipboard.writeText(value)
      return true
    } catch {
      return this.legacyCopy(value)
    }
  }

  legacyCopy(value) {
    const area = document.createElement("textarea")
    area.value = value
    area.readOnly = true
    area.className = "sr-only"
    document.body.append(area)
    area.select()
    let copied = false
    try { copied = document.execCommand("copy") } catch { copied = false }
    area.remove()
    return copied
  }

  confirm() {
    const original = this.buttonTarget.innerHTML
    this.buttonTarget.textContent = "Copied"
    this.status.textContent = "Copied"
    setTimeout(() => { this.buttonTarget.innerHTML = original; this.status.textContent = "" }, 1600)
  }

  // A visible, read-only box (the source itself when it's one), selected for copying by hand.
  reveal(value) {
    let box = this.sourceTarget.type === "hidden" ? this.manualBox : this.sourceTarget
    if (!box) {
      box = this.manualBox = document.createElement("input")
      box.type = "text"
      box.readOnly = true
      box.value = value
      box.className = "input text-sm2"
      box.setAttribute("aria-label", "Link to copy")
      this.buttonTarget.after(box)
    }
    box.focus()
    box.select()
    this.status.textContent = "Couldn't copy. The link is selected: copy it yourself."
  }
}
