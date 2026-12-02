import { Controller } from "@hotwired/stimulus"

// Turns off the fields that only matter while a checkbox is ticked (the request form's "Let
// search engines find…" needs "Take requests online"). Disabled fields aren't sent, so the
// server keeps what they had; it ignores them too when the box is off.
//
//   <div data-controller="dependent">
//     <input type="checkbox" data-dependent-target="source" data-action="dependent#update">
//     <div data-dependent-target="field">…inputs…</div>
//   </div>
//
// A field with data-dependent-hide is hidden too (QTE-09: the cancel dialog's note for work not
// going ahead). The source can be a radio button: give the group's other buttons the same action.
export default class extends Controller {
  static targets = ["source", "field"]

  connect() {
    this.update()
  }

  update() {
    const on = this.sourceTarget.checked
    this.fieldTargets.forEach((field) => {
      field.querySelectorAll("input, select, textarea").forEach((input) => { input.disabled = !on })
      if (field.hasAttribute("data-dependent-hide")) field.hidden = !on
    })
  }
}
