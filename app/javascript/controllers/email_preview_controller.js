import { Controller } from "@hotwired/stimulus"

// PLT-30: the Send page's email preview follows the form as it's typed (To, Subject, Message),
// before anything is sent. To and Subject show above the email; the email itself is the real one
// (owner, 2026-12-21), drawn again by the server a moment after typing stops.
export default class extends Controller {
  static targets = ["toField", "subjectField", "messageField", "to", "subject", "frame"]
  static values = { delay: { type: Number, default: 500 } }

  connect() { this.update({ type: "connect" }) }
  disconnect() { clearTimeout(this.timer) }

  update(event) {
    const to = this.hasToFieldTarget ? this.toFieldTarget.value.trim() : ""
    const subject = this.hasSubjectFieldTarget ? this.subjectFieldTarget.value.trim() : ""
    this.toTargets.forEach((target) => { target.textContent = to || "(no one yet)" })
    this.subjectTargets.forEach((target) => { target.textContent = subject || "(no subject)" })
    if (event?.type === "connect") return // the frames start with what the form has

    clearTimeout(this.timer)
    this.timer = setTimeout(() => this.redraw(to, subject), this.delayValue)
  }

  redraw(to, subject) {
    const query = new URLSearchParams()
    if (to) query.set("to", to)
    if (subject) query.set("subject", subject)
    const message = this.hasMessageFieldTarget ? this.messageFieldTarget.value : ""
    if (message.trim()) query.set("message", message)
    this.frameTargets.forEach((frame) => { frame.src = `${frame.dataset.src}?${query}` })
  }
}
