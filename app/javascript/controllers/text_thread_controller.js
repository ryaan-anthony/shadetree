import { Controller } from "@hotwired/stimulus"

// NTF-08: a conversation opens at its newest text and stays there as more come. With a url it asks
// every few seconds, while the page is looked at, whether anything changed (204 when not), and
// says so to a screen reader when the client wrote.
export default class extends Controller {
  static targets = ["status"]
  static values = { url: String, new: String, at: String, every: { type: Number, default: 8000 } }

  connect() {
    const at = this.atValue && document.getElementById(this.atValue) // "Show earlier texts": stay where they were
    if (at) this.element.scrollTop += at.getBoundingClientRect().top - this.element.getBoundingClientRect().top
    else this.toEnd()
    if (this.hasUrlValue) this.timer = setInterval(() => this.check(), this.everyValue)
  }

  disconnect() {
    clearInterval(this.timer)
  }

  async check() {
    if (document.hidden || this.asking || this.element.contains(document.activeElement?.closest("form"))) return

    this.asking = true
    try {
      const url = new URL(this.urlValue, window.location.href)
      url.searchParams.set("seen", this.thread?.dataset.version || "")
      const response = await fetch(url, { headers: { Accept: "text/vnd.turbo-stream.html" }, credentials: "same-origin" })
      if (response.status !== 200 || response.redirected || !this.element.isConnected) return

      const newest = this.thread?.dataset.newest
      const atEnd = this.element.scrollHeight - this.element.scrollTop - this.element.clientHeight < 80
      window.Turbo.renderStreamMessage(await response.text())
      requestAnimationFrame(() => {
        if (atEnd) this.toEnd()
        if (this.hasStatusTarget && Number(this.thread?.dataset.newest) > Number(newest)) this.statusTarget.textContent = this.newValue
      })
    } catch {
      // Offline for a moment: the next check catches up.
    } finally {
      this.asking = false
    }
  }

  toEnd() {
    this.element.scrollTop = this.element.scrollHeight
  }

  get thread() {
    return this.element.querySelector("[data-version]")
  }
}
