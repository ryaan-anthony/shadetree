import { Controller } from "@hotwired/stimulus"

// QTE-11 (owner, 2026-12-19): Mark approved's one-tap choices. A choice puts its words in the
// note (replacing what's there) and shows as pressed; the note can still be edited. Emptying the
// note lets go of the choice.
export default class extends Controller {
  static targets = ["choice", "note"]

  pick(event) {
    const choice = event.currentTarget
    this.noteTarget.value = choice.textContent.trim()
    this.choiceTargets.forEach((each) => each.setAttribute("aria-pressed", String(each === choice)))
    this.noteTarget.dispatchEvent(new Event("input", { bubbles: true })) // the kit's error goes once it's filled
    this.noteTarget.focus()
    this.noteTarget.setSelectionRange(this.noteTarget.value.length, this.noteTarget.value.length)
  }

  typed() {
    if (!this.noteTarget.value.trim()) this.choiceTargets.forEach((each) => each.setAttribute("aria-pressed", "false"))
  }
}
