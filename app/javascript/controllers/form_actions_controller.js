import { Controller } from "@hotwired/stimulus"

// PLT-27: a form's actions stay in reach (owner, 2026-12-19). The row is position: sticky at the
// bottom of the screen (.form-actions), so it rides along while the end of the form is below the
// screen and settles back in place at the end. This only marks it while it rides (.is-stuck),
// for the bar's look: a marker just after the row is out of view below the screen.
export default class extends Controller {
  connect() {
    this.end = document.createElement("div")
    this.end.className = "form-actions-end"
    this.end.setAttribute("aria-hidden", "true")
    this.element.after(this.end)
    this.observer = new IntersectionObserver(([entry]) => {
      this.element.classList.toggle("is-stuck", !entry.isIntersecting && entry.boundingClientRect.top > 0)
    })
    this.observer.observe(this.end)
  }

  disconnect() {
    this.observer?.disconnect()
    this.end?.remove()
  }
}
