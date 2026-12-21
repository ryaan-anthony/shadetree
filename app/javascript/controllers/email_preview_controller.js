import { Controller } from "@hotwired/stimulus"

// PLT-30: the Send page's email preview follows the form as it's typed (To, Subject, Message),
// before anything is sent. Paragraphs and line breaks as the email keeps them.
export default class extends Controller {
  static targets = ["toField", "subjectField", "messageField", "to", "subject", "message"]

  connect() { this.update() }

  update() {
    if (this.hasToTarget) this.toTarget.textContent = this.hasToFieldTarget ? this.toFieldTarget.value.trim() || "(no one yet)" : ""
    if (this.hasSubjectTarget && this.hasSubjectFieldTarget) this.subjectTarget.textContent = this.subjectFieldTarget.value.trim() || "(no subject)"
    if (!this.hasMessageTarget || !this.hasMessageFieldTarget) return

    const text = this.messageFieldTarget.value.trim()
    const paragraphs = text ? text.split(/\n{2,}/) : [this.messageTarget.dataset.empty]
    this.messageTarget.replaceChildren(...paragraphs.map((paragraph) => {
      const p = document.createElement("p")
      if (!text) p.className = "text-muted"
      paragraph.split("\n").forEach((line, index) => {
        if (index) p.append(document.createElement("br"))
        p.append(line)
      })
      return p
    }))
  }
}
