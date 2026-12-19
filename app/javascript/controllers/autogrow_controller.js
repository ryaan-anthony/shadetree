import { Controller } from "@hotwired/stimulus"

// PLT-26: a message box that grows with its text, so its last line is never cut off (the Send
// pages). It never shrinks below its rows. A script that fills it in dispatches "input".
//
//   <textarea rows="8" data-controller="autogrow" data-action="autogrow#resize resize@window->autogrow#resize">
export default class extends Controller {
  connect() {
    this.resize()
  }

  resize() {
    const box = this.element
    const style = getComputedStyle(box)
    const borders = parseFloat(style.borderTopWidth) + parseFloat(style.borderBottomWidth)
    // Shrinking it to measure shortens the page for a moment, which would scroll it up: keep the place.
    const { scrollX, scrollY } = window
    box.style.height = "auto"
    box.style.height = `${box.scrollHeight + borders}px`
    if (window.scrollY !== scrollY || window.scrollX !== scrollX) window.scrollTo(scrollX, scrollY)
  }
}
