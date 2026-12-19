import { Controller } from "@hotwired/stimulus"

// CLI-08: on a client's only email, "Send invoices to this email" shows checked and locked,
// with a note saying why: invoices go there anyway. Adding a second email unlocks it (still
// checked, so invoices keep going there until another is picked); removing back to one locks
// the one left. Removed saved rows stay in the page, hidden, so they don't count.
export default class extends Controller {
  static targets = ["box", "note"]

  boxTargetConnected() { this.refresh() }
  boxTargetDisconnected() { this.refresh() }

  refresh() {
    const shown = this.boxTargets.filter((box) => !this.rowOf(box)?.hidden)
    const locked = shown.length === 1
    shown.forEach((box) => {
      if (locked) box.checked = true
      box.disabled = locked
      const note = this.rowOf(box)?.querySelector("[data-only-email-target=note]")
      if (note) note.hidden = !locked
    })
  }

  rowOf(box) { return box.closest("[data-nested-fields-target=row]") }
}
