import { Controller } from "@hotwired/stimulus"

// PLT-19: a list's one status region, outside the results frame it describes, so a screen reader
// hears every search or filter render (a live region that is itself replaced isn't announced
// reliably). It reads the frame's [data-results-summary] ("6 quotes"), or its empty state's title.
//
//   <p class="sr-only" role="status" data-controller="results-status" data-results-status-frame-value="quote_results"></p>
//
// #468: Previous and Next sit inside the frame, so the button pressed is replaced with the
// results. Focus goes back to the same button in the new page (or the other one, when it's now
// disabled at the first or last page), so keyboard and screen reader users keep their place.
// When the new page has neither (the list now fits on one page), the pager itself takes focus.
export default class extends Controller {
  static values = { frame: String }

  connect() {
    this.rendered = (event) => {
      if (event.target.id !== this.frameValue) return
      this.announce(event.target)
      this.refocus(event.target)
    }
    this.submitting = (event) => {
      const submitter = event.detail.formSubmission?.submitter
      const frame = document.getElementById(this.frameValue)
      this.paged = submitter?.dataset.pagination && frame?.contains(submitter) ? submitter.dataset.pagination : null
    }
    document.addEventListener("turbo:frame-render", this.rendered)
    document.addEventListener("turbo:submit-start", this.submitting)
  }

  disconnect() {
    document.removeEventListener("turbo:frame-render", this.rendered)
    document.removeEventListener("turbo:submit-start", this.submitting)
  }

  refocus(frame) {
    const pressed = this.paged
    this.paged = null
    if (!pressed) return

    const other = pressed === "next" ? "previous" : "next"
    const target = frame.querySelector(`[data-pagination="${pressed}"]:not(:disabled)`) || frame.querySelector(`[data-pagination="${other}"]:not(:disabled)`)
    if (target) return target.focus()

    // PLT-26: the list now fits on one page, so neither button is there: its "Showing" line takes focus.
    const pager = frame.querySelector(".pagination")
    pager?.setAttribute("tabindex", "-1")
    pager?.focus()
  }

  announce(frame) {
    const source = frame.querySelector("[data-results-summary]") || frame.querySelector(".empty-title")
    this.element.textContent = source ? source.textContent.trim().replace(/\s+/g, " ") : ""
  }
}
