import { Controller } from "@hotwired/stimulus"

// #647: a "Show password" box that shows or hides every password field it wraps (sign-in, reset).
// Hidden without JavaScript, where it couldn't work. Fields go back to hidden before the form is
// sent, so the browser never offers to save the page with the password showing.
export default class extends Controller {
  static targets = ["input", "toggle", "box"]

  connect() {
    this.boxTarget.hidden = false
    this.update()
  }

  update() {
    const type = this.toggleTarget.checked ? "text" : "password"
    this.inputTargets.forEach((input) => { input.type = type })
  }

  hide() {
    this.toggleTarget.checked = false
    this.update()
  }
}
