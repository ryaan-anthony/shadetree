import { Controller } from "@hotwired/stimulus"

// ACC-10: the "Continue with Google" form on the sign-in page carries "Keep me signed in" from the
// password form, so Google sign-ins honour it too. OmniAuth keeps the address's query, so it's
// added there.
export default class extends Controller {
  copy() {
    const box = document.querySelector("input[type=checkbox][name='user[remember_me]']")
    const url = new URL(this.element.action, window.location.href)
    if (box && box.checked) url.searchParams.set("remember_me", "1")
    else url.searchParams.delete("remember_me")
    this.element.action = url.pathname + url.search
  }
}
