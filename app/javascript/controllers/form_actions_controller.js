import { Controller } from "@hotwired/stimulus"

// PLT-27: a form's actions stay in reach (owner, 2026-12-19). The row is position: sticky at the
// bottom of the screen (.form-actions, 1px past the edge), so it rides along while the end of the
// form is below the screen and settles back in place at the end. This only marks it while it
// rides (.is-stuck), for the bar's look: riding, that last pixel is out of view below the screen
// (or the dialog it scrolls in), so it isn't wholly visible; in place, it is.
export default class extends Controller {
  connect() {
    this.observer = new IntersectionObserver(([entry]) => {
      const below = entry.boundingClientRect.top > (entry.rootBounds?.top ?? 0)
      this.element.classList.toggle("is-stuck", entry.intersectionRatio < 1 && below)
    }, { root: scroller(this.element), threshold: [1] })
    this.observer.observe(this.element)
  }

  disconnect() {
    this.observer?.disconnect()
  }
}

// The nearest ancestor that scrolls (a dialog's body), or null for the page.
function scroller(element) {
  for (let node = element.parentElement; node && node !== document.body; node = node.parentElement) {
    if (/(auto|scroll)/.test(getComputedStyle(node).overflowY)) return node
  }
  return null
}
