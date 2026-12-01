import { Controller } from "@hotwired/stimulus"

// Below this width the sidebar is a drawer (components.css: .side at min-width 960px).
const NARROW = "(max-width: 959.98px)"
// PLT-23: Collapse menu is remembered per browser in this cookie, so the server renders the
// shell already collapsed (no flash on load, no inline script).
const COOKIE = "sidebar"
const YEAR = 60 * 60 * 24 * 365

// The staff app's sidebar becomes a drawer below the desktop breakpoint. Closed, the drawer is
// only slid off screen, so it's also inert: keyboard and screen-reader users can't reach its
// links (#456). On desktop it's shown unless collapsed (PLT-23), and never inert.
export default class extends Controller {
  static targets = ["panel", "scrim", "toggle", "collapse"]

  connect() {
    this.media = window.matchMedia(NARROW)
    // Back to desktop width: a drawer left open on the phone layout closes, so neither toggle
    // claims an open menu and no scrim lingers.
    this.sync = () => {
      if (!this.media.matches && this.panelTarget.dataset.open === "true") this.reset()
      this.syncInert()
    }
    this.media.addEventListener("change", this.sync)
    // Turbo keeps a copy of the page for Back: keep it with the drawer closed, so going back
    // doesn't bring back an open drawer and its scrim with focus on the page.
    this.beforeCache = () => this.reset()
    document.addEventListener("turbo:before-cache", this.beforeCache)
    // A page from Turbo's cache (Back, or a preview) shows Collapse menu as it was then; the
    // cookie is the choice now.
    this.collapsedState = /(^|;\s*)sidebar=collapsed(;|$)/.test(document.cookie)
    this.syncInert()
  }

  set collapsedState(value) {
    if (value) this.element.dataset.collapsed = "true"
    else delete this.element.dataset.collapsed
  }

  disconnect() {
    this.media.removeEventListener("change", this.sync)
    document.removeEventListener("turbo:before-cache", this.beforeCache)
  }

  get collapsed() {
    return this.element.dataset.collapsed === "true"
  }

  // The top bar's menu button: the drawer on a phone; on desktop it brings back a collapsed menu.
  open() {
    if (!this.media.matches) {
      if (this.collapsed) this.expand()
      return
    }
    this.panelTarget.dataset.open = "true"
    this.scrimTarget.hidden = false
    this.toggleTargets.forEach((el) => el.setAttribute("aria-expanded", "true"))
    this.syncInert()
    this.panelTarget.querySelector("a, button")?.focus()
  }

  // Focus goes back to the toggle when it was in the drawer, or when the scrim was clicked (the
  // click has already moved focus to the page).
  close(event) {
    if (this.panelTarget.dataset.open !== "true") return
    const hadFocus = this.panelTarget.contains(document.activeElement) || event?.currentTarget === this.scrimTarget
    this.reset()
    if (hadFocus) this.focusToggle()
  }

  // PLT-23: Collapse menu. On desktop it hides the menu until the top bar's button brings it back;
  // on a phone it closes the drawer.
  collapse() {
    if (this.media.matches) return this.close()
    this.collapsedState = true
    this.writeCookie("collapsed", YEAR)
    this.focusToggle()
  }

  expand() {
    this.collapsedState = false
    this.writeCookie("", 0)
    if (this.hasCollapseTarget) this.collapseTarget.focus()
  }

  // The guided tour shows a collapsed menu for a stop in it, and hides it again after, without
  // touching the remembered choice or focus.
  peek(shown) {
    if (shown && this.collapsed) {
      this.peeking = true
      this.collapsedState = false
    } else if (!shown && this.peeking) {
      this.peeking = false
      this.collapsedState = true
    }
  }

  writeCookie(value, maxAge) {
    const secure = location.protocol === "https:" ? "; secure" : ""
    document.cookie = `${COOKIE}=${value}; path=/; max-age=${maxAge}; samesite=lax${secure}`
  }

  reset() {
    this.panelTarget.dataset.open = "false"
    this.scrimTarget.hidden = true
    this.toggleTargets.forEach((el) => el.setAttribute("aria-expanded", "false"))
    this.syncInert()
  }

  closeOnEscape(event) {
    if (event.key === "Escape") this.close()
  }

  focusToggle() {
    this.toggleTargets.find((el) => el.getClientRects().length)?.focus()
  }

  syncInert() {
    this.panelTarget.inert = this.media.matches && this.panelTarget.dataset.open !== "true"
  }
}
