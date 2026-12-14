import { Controller } from "@hotwired/stimulus"

// A closed <details> opens when the address's #fragment points inside it (a link to a table in a
// collapsed section, like Settings → Plan's "Compare every limit and feature"), then scrolls to it.
export default class extends Controller {
  connect() {
    this.open = this.open.bind(this)
    window.addEventListener("hashchange", this.open)
    this.open()
  }

  disconnect() {
    window.removeEventListener("hashchange", this.open)
  }

  open() {
    const id = decodeURIComponent(window.location.hash.slice(1))
    if (!id) return
    const target = document.getElementById(id)
    if (!target || !this.element.contains(target) || this.element.open) return
    this.element.open = true
    target.scrollIntoView({ block: "start" })
  }
}
