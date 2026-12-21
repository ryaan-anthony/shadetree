import { Controller } from "@hotwired/stimulus"
import { clearFieldError } from "field_errors"

// PLT-27 (owner's mockup, 2026-12-19): the client form's two rules, said before it's sent, with
// the server's words: a name or a company, and an email or a phone. Each is a missing value
// (data-field-required), so field_errors.js shows it under its field only on submit, with the
// form's other problems. The server still checks both.
const NAME = "Name can't be blank. Give a name or a company"
const CONTACT = "Add an email or a phone number so you can reach this client."

export default class extends Controller {
  connect() {
    this.check = () => this.update()
    this.element.addEventListener("input", this.check)
    this.element.addEventListener("nested-fields:removed", this.check)
    this.update()
  }

  disconnect() {
    for (const type of ["input", "nested-fields:removed"]) this.element.removeEventListener(type, this.check)
  }

  update() {
    const name = this.element.querySelector("[name='client[display_name]']")
    const company = this.element.querySelector("[name='client[company_name]']")
    if (name && company) this.require(name, !name.value.trim() && !company.value.trim(), NAME)

    const contacts = [...this.element.querySelectorAll("[data-client-matches-target='email'], [data-client-matches-target='phone']")]
      .filter((input) => !input.closest("[hidden], template"))
    contacts.forEach((input, index) => this.require(input, index === 0 && contacts.every((each) => !each.value.trim()), CONTACT))
  }

  require(input, missing, message) {
    if (missing) {
      input.dataset.fieldRequired = ""
      input.setCustomValidity(message)
    } else if ("fieldRequired" in input.dataset) {
      delete input.dataset.fieldRequired
      input.setCustomValidity("")
      clearFieldError(input)
    }
  }
}
