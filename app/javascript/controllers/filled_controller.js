import { Controller } from "@hotwired/stimulus"

// PLT-26: marks a disclosure data-filled while its box holds more than spaces, so its summary
// can say whether it's written (a builder line's Description). The server sets it to start with.
//
//   <details data-controller="filled" data-action="input->filled#update" data-filled>…<textarea>…</details>
export default class extends Controller {
  connect() {
    this.update()
  }

  update() {
    const box = this.element.querySelector("textarea, input")
    this.element.toggleAttribute("data-filled", Boolean(box?.value.trim()))
  }
}
