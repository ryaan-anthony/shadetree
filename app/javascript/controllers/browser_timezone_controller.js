import { Controller } from "@hotwired/stimulus"

// #646: picks the browser's time zone (e.g. "America/Chicago") in the "Name your business" step's
// Time zone picker, so a new business starts in the right zone and the owner can see and change
// it. A zone the list doesn't name is added as its own option. UTC, which privacy browsers report
// whatever the real zone, is never picked: the owner chooses, and Home asks until they do.
export default class extends Controller {
  connect() {
    const select = this.element
    if (select.value) return

    let zone
    try {
      zone = Intl.DateTimeFormat().resolvedOptions().timeZone
    } catch {
      return // older browsers: the owner chooses
    }
    if (!zone || ["UTC", "Etc/UTC", "Etc/GMT", "GMT"].includes(zone)) return

    if (![...select.options].some((option) => option.value === zone)) {
      // At the top, outside "United States" and "Everywhere else", whichever it belongs to.
      select.insertBefore(new Option(zone.replaceAll("_", " "), zone), select.querySelector("optgroup"))
    }
    select.value = zone
  }
}
