import { Controller } from "@hotwired/stimulus"

// NTF-04: the automation form shows only the conditions and actions that fit the chosen trigger
// (each option lists the subjects it fits in data-subjects), and opens an option's own fields
// when its box is ticked. Hidden options are disabled so they aren't sent.
// #501: hints show for the triggers in their data-triggers ("" while none is chosen), and the
// template list is fetched again when the owner comes back from adding one in another tab.
export default class extends Controller {
  static targets = ["trigger", "option", "delay", "unit", "hint", "templates"]
  static maxDelay = { days: 90, hours: 2160, minutes: 129600 } // 90 days in each unit

  connect() {
    this.refresh()
    this.reloadTemplates = this.reloadTemplates.bind(this)
    document.addEventListener("visibilitychange", this.reloadTemplates)
  }

  disconnect() { document.removeEventListener("visibilitychange", this.reloadTemplates) }

  limitDelay() {
    this.delayTarget.max = this.constructor.maxDelay[this.unitTarget.value]
  }

  refresh() {
    const chosen = this.triggerTarget.selectedOptions[0]
    const subject = chosen?.dataset.subject
    this.hintTargets.forEach((hint) => {
      hint.hidden = !hint.dataset.triggers.split(" ").includes(chosen?.value || "")
    })
    this.optionTargets.forEach((option) => {
      const fits = option.dataset.subjects.split(" ").includes(subject)
      option.hidden = !fits
      const box = option.querySelector("input[type=checkbox]")
      option.querySelectorAll("input, select").forEach((input) => {
        input.disabled = !fits || (input !== box && box && !box.checked)
      })
      const details = option.querySelector("[data-option-details]")
      if (details) details.hidden = !(fits && (!box || box.checked))
    })
  }

  reloadTemplates() {
    if (document.visibilityState !== "visible" || !this.hasTemplatesTarget) return
    const frame = this.templatesTarget
    this.chosenTemplate = frame.querySelector("select")?.value
    if (frame.src) frame.reload()
    else frame.src = frame.dataset.reloadUrl
  }

  // Keeps the template that was chosen, if it's still there.
  templatesLoaded() {
    const select = this.templatesTarget.querySelector("select")
    if (select && this.chosenTemplate && [...select.options].some((o) => o.value === this.chosenTemplate)) select.value = this.chosenTemplate
    this.refresh()
  }
}
