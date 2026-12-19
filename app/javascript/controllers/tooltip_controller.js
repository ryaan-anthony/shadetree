import { Controller } from "@hotwired/stimulus"

// PLT-26: every icon-only button or link on staff pages shows its name on hover and on keyboard
// focus, with nothing to add to the button: its aria-label (or its .sr-only text) is the hint.
// One tooltip for the page, on <body data-controller="tooltip">. It's a manual popover, so it
// sits above an open dialog too. It's aria-hidden (the name is already the button's), goes on
// Escape, a press, a scroll or leaving the button, and stays while the pointer is over it.
const CONTROLS = "button, a[href], summary"
const DELAY = 300

export default class extends Controller {
  connect() {
    this.tip = document.createElement("div")
    this.tip.className = "tooltip"
    this.tip.setAttribute("popover", "manual")
    this.tip.setAttribute("aria-hidden", "true")
    this.tip.dataset.turboTemporary = ""
    document.body.append(this.tip)

    this.listeners = {
      pointerover: (event) => { if (event.pointerType !== "touch") this.hover(event) },
      pointerout: (event) => this.leave(event),
      focusin: (event) => { if (event.target.matches?.(":focus-visible")) this.show(this.controlFor(event.target), 0) },
      focusout: () => this.hide(),
      pointerdown: () => this.hide(),
      click: () => this.hide(),
      keydown: (event) => { if (event.key === "Escape" || event.key === "Enter" || event.key === " ") this.hide() },
      scroll: () => this.hide(),
      "turbo:before-render": () => this.hide()
    }
    for (const [type, listener] of Object.entries(this.listeners)) document.addEventListener(type, listener, true)
  }

  disconnect() {
    for (const [type, listener] of Object.entries(this.listeners)) document.removeEventListener(type, listener, true)
    this.hide()
    this.tip.remove()
  }

  hover(event) {
    if (this.tip.contains(event.target)) return clearTimeout(this.leaving)
    const control = this.controlFor(event.target)
    if (control && control === this.current) return clearTimeout(this.leaving)
    this.show(control, DELAY)
  }

  leave(event) {
    const into = event.relatedTarget
    if (into && (this.current?.contains(into) || this.tip.contains(into))) return
    clearTimeout(this.leaving)
    this.leaving = setTimeout(() => this.hide(), 100)
  }

  controlFor(node) {
    const control = node?.closest?.(CONTROLS)
    return control && hintFor(control) ? control : null
  }

  show(control, delay) {
    this.hide()
    if (!control) return
    this.current = control
    this.showing = setTimeout(() => {
      if (!control.isConnected || control.disabled) return
      this.tip.textContent = hintFor(control)
      try { this.tip.showPopover() } catch { return }
      this.place(control)
    }, delay)
  }

  hide() {
    clearTimeout(this.showing)
    clearTimeout(this.leaving)
    this.current = null
    if (this.tip?.matches(":popover-open")) this.tip.hidePopover()
  }

  // Below the control, centred and kept inside the window; above it when there's no room below.
  place(control) {
    const box = control.getBoundingClientRect()
    const tip = this.tip.getBoundingClientRect()
    const gap = 6
    const edge = 8
    const left = Math.min(Math.max(box.left + (box.width - tip.width) / 2, edge), window.innerWidth - tip.width - edge)
    const below = box.bottom + gap
    const top = below + tip.height > window.innerHeight - edge ? box.top - gap - tip.height : below
    this.tip.style.left = `${Math.max(left, edge)}px`
    this.tip.style.top = `${Math.max(top, edge)}px`
  }
}

// A control's hint: its name, when it shows no text of its own (only an icon).
function hintFor(control) {
  if (visibleText(control)) return null
  const name = control.getAttribute("aria-label") || control.querySelector(".sr-only")?.textContent
  return name?.trim().replace(/\s+/g, " ") || null
}

function visibleText(node) {
  for (const child of node.childNodes) {
    if (child.nodeType === Node.TEXT_NODE && child.textContent.trim()) return true
    if (child.nodeType !== Node.ELEMENT_NODE) continue
    if (child.matches("svg, .sr-only, [aria-hidden=true], [hidden]")) continue
    if (visibleText(child)) return true
  }
  return false
}
