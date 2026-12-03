import { Controller } from "@hotwired/stimulus"

// JOB-11: a running timer counts up ("1h 05m"), and Start keeps the time it was tapped. Tapped
// without signal, the start waits and goes once the phone is back online, saying when it was tapped
// and when it was sent (both on the phone's clock): the server keeps how long it waited, up to 24
// hours, marked "recorded offline", so a phone whose clock is off can't move the start.
// Without this controller the forms still post normally, at the server's time.
export default class extends Controller {
  static targets = ["elapsed", "at", "sent", "waiting"]
  static values = { started: String, now: String } // now: the server's time when the page was made

  connect() {
    // Counted on the server's clock, so a phone whose clock is off still shows the right time.
    this.offset = this.nowValue ? Date.parse(this.nowValue) - Date.now() : 0
    if (this.hasStartedValue && this.startedValue) {
      this.tick()
      this.interval = setInterval(() => this.tick(), 15_000)
    }
    this.online = () => this.sendWaiting()
    window.addEventListener("online", this.online)
  }

  disconnect() {
    clearInterval(this.interval)
    window.removeEventListener("online", this.online)
  }

  tick() {
    const seconds = Math.max(0, (Date.now() + this.offset - Date.parse(this.startedValue)) / 1000)
    const minutes = Math.floor(seconds / 60)
    const hours = Math.floor(minutes / 60)
    const text = hours > 0 ? `${hours}h ${String(minutes % 60).padStart(2, "0")}m` : `${minutes}m`
    this.elapsedTargets.forEach((target) => { target.textContent = text })
  }

  // On submit: the time it was tapped; offline, the form waits for signal.
  stamp(event) {
    const form = event.target
    const at = form.querySelector("[data-timer-target=at]")
    if (at && !at.value) at.value = new Date().toISOString()
    const sent = form.querySelector("[data-timer-target=sent]")
    if (sent) sent.value = new Date().toISOString() // again when a waiting start goes
    if (navigator.onLine === false) {
      event.preventDefault()
      this.pending = form
      this.waitingTargets.forEach((target) => target.removeAttribute("hidden"))
    }
  }

  sendWaiting() {
    const form = this.pending
    if (!form) return
    this.pending = null
    form.requestSubmit()
  }
}
