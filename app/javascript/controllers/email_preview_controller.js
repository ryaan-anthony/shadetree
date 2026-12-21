import { Controller } from "@hotwired/stimulus"

// PLT-30: the Send page's email preview follows the form as it's typed (To, Subject, Message),
// before anything is sent. To and Subject show above the email; the email itself is the real one
// (owner, 2026-12-21), drawn again by the server a moment after typing stops. What's typed goes
// by POST (the poster form), so it stays out of addresses and logs.
export default class extends Controller {
  static targets = ["toField", "subjectField", "messageField", "to", "subject", "frame", "poster"]
  static values = { delay: { type: Number, default: 500 }, retyped: Boolean }

  connect() {
    this.show()
    // The page came back with what was typed (a refused send): the frames start from the usual wording.
    if (this.retypedValue) this.redraw()
  }

  disconnect() { clearTimeout(this.timer) }

  update() {
    this.show()
    clearTimeout(this.timer)
    this.timer = setTimeout(() => this.redraw(), this.delayValue)
  }

  show() {
    const to = this.hasToFieldTarget ? this.toFieldTarget.value.trim() : ""
    const subject = this.hasSubjectFieldTarget ? this.subjectFieldTarget.value.trim() : ""
    this.toTargets.forEach((target) => { target.textContent = to || "(no one yet)" })
    this.subjectTargets.forEach((target) => { target.textContent = subject || "(no subject)" })
  }

  redraw() {
    if (!this.hasPosterTarget) return
    const form = this.posterTarget
    form.elements["quote_send[subject]"].value = this.hasSubjectFieldTarget ? this.subjectFieldTarget.value : ""
    form.elements["quote_send[message]"].value = this.hasMessageFieldTarget ? this.messageFieldTarget.value : ""
    this.frameTargets.forEach((frame) => {
      form.target = frame.name
      form.submit()
    })
  }
}
