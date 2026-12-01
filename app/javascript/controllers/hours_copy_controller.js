import { Controller } from "@hotwired/stimulus"

// CAT-06 (SH-060): "Copy to weekdays" on the hours form. Puts Monday's opening and closing
// times on Monday to Friday (the rows marked as targets) and ticks each one open; Saturday and
// Sunday stay as they are (owner, 2026-12-01). Nothing is saved until "Save hours". While Monday
// is closed its hidden fields hold 8 am to 5 pm, so a new business gets that week.
//
//   <form data-controller="hours-copy">
//     <input type="checkbox" data-hours-copy-target="open"> <input data-hours-copy-target="opens"> …
//     <button type="button" data-action="hours-copy#copy" data-hours-copy-target="button" hidden>Copy to weekdays</button>
//     <span data-hours-copy-target="status" role="status"></span>
//   </form>
export default class extends Controller {
  static targets = ["open", "opens", "closes", "status", "button"]

  // Shown only once this runs: without JavaScript the button would do nothing.
  connect() {
    this.buttonTargets.forEach((button) => { button.hidden = false })
  }

  copy() {
    const [opens, closes] = [this.opensTargets[0].value, this.closesTargets[0].value]
    this.openTargets.forEach((box) => { box.checked = true })
    this.opensTargets.forEach((field) => { field.value = opens })
    this.closesTargets.forEach((field) => { field.value = closes })
    if (!this.hasStatusTarget) return
    // Cleared first, so pressing it again is announced again.
    this.statusTarget.textContent = ""
    setTimeout(() => { this.statusTarget.textContent = "Copied to Monday to Friday. Save hours to keep them." }, 100)
  }
}
