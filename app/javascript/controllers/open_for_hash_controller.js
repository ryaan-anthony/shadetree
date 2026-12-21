import { Controller } from "@hotwired/stimulus"

// ACC-12: a link to a step folded under "All steps" (/admin#setup-schedule, from the client's
// page after trying it as a client) opens the disclosure, so the step is there to see.
export default class extends Controller {
  connect() {
    this.check = () => this.open()
    window.addEventListener("hashchange", this.check)
    this.open()
  }

  disconnect() { window.removeEventListener("hashchange", this.check) }

  open() {
    const id = decodeURIComponent(location.hash.slice(1))
    const target = id && document.getElementById(id)
    if (!target || !this.element.contains(target) || this.element.open) return
    this.element.open = true
    target.scrollIntoView({ block: "center" })
  }
}
