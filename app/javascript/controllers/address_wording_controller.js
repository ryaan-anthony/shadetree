import { Controller } from "@hotwired/stimulus"

// CLI-08: the region and postal code labels follow the chosen country ("State" and "ZIP code"
// in the US, "Province" and "Postal code" in Canada). Labels come from the server, keyed by
// country code, with "" for a code that has none of its own.
export default class extends Controller {
  static targets = ["country", "region", "postal"]
  static values = { labels: Object }

  update() {
    const [region, postal] = this.labelsValue[this.countryTarget.value] || this.labelsValue[""] || []
    this.relabel(this.regionTarget, region)
    this.relabel(this.postalTarget, postal)
  }

  // The label's first text node is its words; "(optional)" after it stays.
  relabel(input, text) {
    const words = this.element.querySelector(`label[for="${input.id}"]`)?.firstChild
    if (text && words?.nodeType === Node.TEXT_NODE) words.nodeValue = text
  }
}
