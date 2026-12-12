import { Controller } from "@hotwired/stimulus"

// The page's "New client" modal (CLI-01) answering client pickers (CLI-02). A picker asks
// with a cancelable "client-picker:new" window event carrying its id; the first modal on the
// page takes the request (so a page that renders two never opens both), and reports back
// with "quick-create:picked" { requester, client } or "quick-create:closed" { requester }.
export default class extends Controller {
  get dialog() {
    return this.element.querySelector("dialog")
  }

  connect() {
    this.onClose = () => {
      this.dispatch("closed", { detail: { requester: this.requester } })
      this.requester = null
    }
    this.dialog.addEventListener("close", this.onClose)
  }

  disconnect() {
    this.dialog.removeEventListener("close", this.onClose)
  }

  requested(event) {
    if (event.defaultPrevented) return
    event.preventDefault()
    this.requester = event.detail?.requester
    this.dialog.showModal()
    this.prefill(event.detail?.query)
  }

  // #652: the picker's search starts the form: a phone number or an email goes in its box,
  // anything else is the name. Only empty boxes are filled. The form loads lazily, so this may
  // wait for it.
  prefill(query) {
    if (!query) return
    const frame = this.element.querySelector("turbo-frame")
    const fill = () => {
      const digits = query.replace(/\D/g, "")
      const selector = query.includes("@") ? "input[type=email]"
        : /^[\d\s()+.-]+$/.test(query) && digits.length >= 7 ? "input[type=tel]" : "input[name='client[display_name]']"
      const input = frame?.querySelector(selector)
      if (!input || input.value !== "") return
      input.value = query
      input.dispatchEvent(new Event("input", { bubbles: true })) // the "already a client?" check
    }
    if (frame?.querySelector("form")) fill()
    else frame?.addEventListener("turbo:frame-load", fill, { once: true })
  }

  picked(event) {
    this.dispatch("picked", { detail: { requester: this.requester, client: event.detail } })
  }
}
