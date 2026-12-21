import { Controller } from "@hotwired/stimulus"

// PLT-30: a preview's text follows a field as it's typed, before it's saved (the request form's
// intro). Empty, it shows what the page shows then (the preview's data-default).
export default class extends Controller {
  static targets = ["source", "preview"]

  update() {
    if (!this.hasPreviewTarget) return // requests off: the preview shows phone and email
    const text = this.sourceTarget.value.trim()
    this.previewTarget.textContent = text || this.previewTarget.dataset.default
  }
}
