import { Controller } from "@hotwired/stimulus"

// QTE-11: a short list of words to add to, rename, reorder and remove before saving it in one go
// (Mark approved's choices, in Settings → Workflow). Each item is a text field with Move up, Move
// down and Remove; a new one comes from the template, focused. The focus stays with what moved,
// and goes to the next item (or Add) after a removal. Add stops at max items.
export default class extends Controller {
  static targets = ["list", "item", "template", "empty", "adder"]
  static values = { max: { type: Number, default: 8 } }

  connect() { this.refresh() }

  add() {
    if (this.itemTargets.length >= this.maxValue) return
    this.listTarget.append(this.templateTarget.content.cloneNode(true))
    this.itemTargets.at(-1).querySelector("input")?.focus()
    this.refresh()
  }

  remove(event) {
    const item = event.target.closest("[data-list-editor-target='item']")
    const next = item.nextElementSibling || item.previousElementSibling
    item.remove()
    ;(next?.querySelector("input") || this.adderTarget).focus()
    this.refresh()
  }

  up(event) { this.move(event, -1) }
  down(event) { this.move(event, 1) }

  move(event, step) {
    const button = event.target.closest("button")
    const item = button.closest("[data-list-editor-target='item']")
    const other = step < 0 ? item.previousElementSibling : item.nextElementSibling
    if (!other) return
    step < 0 ? other.before(item) : other.after(item)
    button.focus()
    this.refresh()
  }

  // Each row is named by its place ("Choice 2", "Move choice 2 up"), so a screen reader can tell them apart.
  refresh() {
    this.itemTargets.forEach((item, index) => {
      const n = index + 1
      item.querySelector("input")?.setAttribute("aria-label", `Choice ${n}`)
      for (const [action, words] of [["up", `Move choice ${n} up`], ["down", `Move choice ${n} down`], ["remove", `Remove choice ${n}`]]) {
        item.querySelector(`[data-action$="#${action}"]`)?.setAttribute("aria-label", words)
      }
    })
    const count = this.itemTargets.length
    if (this.hasEmptyTarget) this.emptyTarget.hidden = count > 0
    if (this.hasAdderTarget) this.adderTarget.disabled = count >= this.maxValue
  }
}
