import { Controller } from "@hotwired/stimulus"

// #622: a running count of ticked boxes against the places there are ("3 of 4 places ticked"),
// marked when there are more ticks than places, so the owner sees it before submitting.
export default class extends Controller {
  static targets = ["box", "output"]
  static values = { max: Number }

  connect() {
    this.update()
  }

  update() {
    if (!this.hasOutputTarget) return

    const ticked = this.boxTargets.filter((box) => box.checked).length
    const over = ticked > this.maxValue
    this.outputTarget.textContent = `${ticked} of ${this.maxValue} places checked${over ? `: uncheck ${ticked - this.maxValue}` : ""}`
    this.outputTarget.classList.toggle(this.outputTarget.dataset.overClass || "text-danger", over)
  }
}
