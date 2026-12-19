import { Controller } from "@hotwired/stimulus"

// CLI-08: on a client's only email, "Send invoices to this email" shows checked and locked,
// with a note saying why: invoices go there anyway. Adding a second email unlocks it (still
// checked, so invoices keep going there until another is picked); removing back to one locks
// the one left. Only saved emails and typed ones count: not an empty new row, nor a removed
// saved row (hidden in the page). Locked, the box's hidden "0" is disabled with it, so saving
// leaves the stored flag as it was.
export default class extends Controller {
  static targets = ["box", "note"]

  boxTargetConnected() { this.refresh() }
  boxTargetDisconnected() { this.refresh() }

  refresh() {
    const emails = this.boxTargets.filter((box) => this.counts(this.rowOf(box)))
    const locked = emails.length === 1
    emails.forEach((box) => this.lock(box, locked))
    this.boxTargets.filter((box) => !emails.includes(box) && !this.rowOf(box)?.hidden).forEach((box) => this.lock(box, false))
  }

  lock(box, locked) {
    const row = this.rowOf(box)
    if (locked) box.checked = true
    box.disabled = locked
    const unchecked = row?.querySelector(`input[type=hidden][name="${box.name}"]`)
    if (unchecked) unchecked.disabled = locked
    const note = row?.querySelector("[data-only-email-target=note]")
    if (note) note.hidden = !locked
  }

  counts(row) {
    if (!row || row.hidden) return false
    return Boolean(row.querySelector("input[name$='[id]']")) || (row.querySelector("input[type=email]")?.value || "").trim() !== ""
  }

  rowOf(box) { return box.closest("[data-nested-fields-target=row]") }
}
