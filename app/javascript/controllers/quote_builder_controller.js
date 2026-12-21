import { Controller } from "@hotwired/stimulus"
import { Turbo } from "@hotwired/turbo-rails"
import { documentTotals, formatMoney, decimal } from "pricing"

// The document builder: quotes (QTE-01) and invoices (PAY-01, scope "invoice"). Lines are rows
// of the one form; their field names carry their position (quote[lines][3][name]) and are
// renumbered whenever rows change. The whole draft
// autosaves shortly after each change and again when the page is hidden (a phone locking or
// switching apps), with keepalive so the request survives the page going away. The server
// answers with a turbo stream: totals from the shared pricing code, line totals, errors and
// the new lock_version (also in an X-Lock-Version header, applied at once so a save queued
// behind this one isn't refused as stale). A save from a stale tab gets a conflict banner
// instead of overwriting newer work.
//
// Saves are sent URL-encoded (far smaller than multipart), with keepalive whenever they fit
// the browser's 64 KiB keepalive limit; while there are unsaved changes, leaving the page asks
// first, and leaving within the app waits for the save (or asks, if it can't be saved). #289:
// saving is automatic; the "Save draft" button is only for when this controller isn't running.
// "Preview as client" and "Send" go through the same one-at-a-time queue.
// Uploading a file submits the whole form as a normal request and pauses autosave.
// Browsers refuse keepalive bodies over 64 KiB; leave room for headers.
const KEEPALIVE_LIMIT = 60 * 1024

// PLT-28: a price as the server reads it (Money.parse): "45", "1,250.00", "$12.5"; null for what
// it would refuse (a decimal comma, letters), so the totals wait for the save to say why.
function priceCents(text, exponent) {
  const plain = String(text || "").trim().replace(/^\$/, "").replace(/\s/g, "")
  if (plain === "") return 0n
  if (plain.includes(",") && !/^\d{1,3}(,\d{3})+(\.\d*)?$/.test(plain)) return null
  const value = decimal(plain.replace(/,/g, ""))
  if (!value) return null
  const [n, d] = value
  const scaled = n * 10n ** BigInt(exponent)
  const sign = scaled < 0n ? -1n : 1n
  const a = scaled < 0n ? -scaled : scaled
  return sign * ((2n * a + d) / (2n * d))
}

// The server keeps quantities and percents to 4 places (half up); the live figures use the same.
function fourPlaces(text) {
  const value = decimal(text)
  if (!value) return null
  const [n, d] = value
  const a = n < 0n ? -n : n
  const scaled = (2n * a * 10000n + d) / (2n * d)
  const digits = scaled.toString().padStart(5, "0")
  return `${n < 0n ? "-" : ""}${digits.slice(0, -4)}.${digits.slice(-4)}`
}

export default class extends Controller {
  static targets = ["form", "line", "lines", "template", "empty", "status", "property", "fallback", "bar", "barTotal"]
  static values = { propertyUrl: String, delay: { type: Number, default: 700 }, scope: { type: String, default: "quote" }, pricing: Object }

  connect() {
    this.dirty = false
    this.saving = null
    this.failed = false
    // #289: autosave is running, so the button for when it isn't goes away.
    this.fallbackTargets.forEach((button) => { button.hidden = true })
    this.onHide = () => { if (document.visibilityState === "hidden") this.flush() }
    this.onPageHide = () => this.flush()
    document.addEventListener("visibilitychange", this.onHide)
    window.addEventListener("pagehide", this.onPageHide)
    // #289: a visit within the app waits for the save, then goes on; if the work can't be saved
    // (refused, signed out, a conflict), it asks before leaving it behind.
    this.onBeforeVisit = (event) => {
      if (this.leaving || !this.unsaved()) return
      event.preventDefault()
      this.leaveAfterSave(event.detail.url)
    }
    document.addEventListener("turbo:before-visit", this.onBeforeVisit)
    this.onBeforeUnload = (event) => {
      if (this.uploading || (!this.unsaved() && !this.photosTicked())) return
      this.flush()
      event.preventDefault()
      event.returnValue = ""
    }
    window.addEventListener("beforeunload", this.onBeforeUnload)
    this.keepSaved()
  }

  // PLT-28 (owner, 2026-12-19; bug #728): the totals keep up with typing, worked out here with the
  // server's own rules (pricing.js), before the save returns. The save's answer replaces them: the
  // saved figures win. A refused save puts back the last saved ones (#493). What can't be read
  // yet (a half-typed price) leaves the figures as they are.
  liveTotals() {
    if (!this.hasPricingValue || !this.pricingValue.currency) return
    const pricing = this.pricingValue
    const field = (name) => this.formTarget.elements.namedItem(`${this.scopeValue}[${name}]`)
    const exponent = pricing.currency.exponent
    const lines = []
    const keys = []
    for (const row of this.lineTargets) {
      const get = (name) => row.querySelector(`[data-field="${name}"]:not([type=hidden])`) || row.querySelector(`[data-field="${name}"]`)
      const typed = (get("quantity")?.value || "").trim()
      if (typed.includes(",")) return // the server reads a comma its own way; the save says
      const quantity = fourPlaces(typed)
      const unitPrice = priceCents(get("unit_price")?.value, exponent)
      if (quantity === null || unitPrice === null || quantity.startsWith("-")) return // a negative quantity is refused (#493)
      const kind = get("discount_kind")?.value
      const rawDiscount = (get("discount_value")?.value || "").trim()
      let discount = null
      if (kind === "percent" && rawDiscount) {
        if (!fourPlaces(rawDiscount)) return
        discount = { kind, value: fourPlaces(rawDiscount) }
      } else if (kind === "amount" && rawDiscount) {
        const cents = priceCents(rawDiscount, exponent)
        if (cents === null) return
        discount = { kind, value: cents }
      }
      const taxable = row.querySelector('input[type=checkbox][data-field="taxable"]')
      const key = row.dataset.key
      lines.push({ quantity, unitPrice, discount, share: pricing.lineShares?.[key] || 0, taxRates: taxable?.checked ? (pricing.lineRates?.[key] || pricing.taxRates) : [] })
      keys.push(key)
    }
    for (const credit of pricing.credits || []) lines.push({ ...credit, credit: true })

    let documentDiscount = null
    const kind = field("discount_kind")?.value
    const raw = (field("discount_value")?.value || "").trim()
    if (kind === "percent" && raw) {
      if (!fourPlaces(raw)) return
      documentDiscount = { kind, value: fourPlaces(raw) }
    } else if (kind === "amount" && raw) {
      const cents = priceCents(raw, exponent)
      if (cents === null) return
      documentDiscount = { kind, value: cents }
    }
    const includes = this.formTarget.querySelector(`input[type=checkbox][name="${this.scopeValue}[prices_include_tax]"]`)
    const pricesIncludeTax = includes ? includes.checked : pricing.pricesIncludeTax

    const rates = Object.fromEntries(Object.entries(pricing.rates || {}).map(([key, rate]) => [key, rate.percent]))
    let totals
    try {
      totals = documentTotals({ lines, discount: documentDiscount, pricesIncludeTax, share: pricing.share || [], prior: pricing.prior || {}, rates })
    } catch {
      return
    }
    keys.forEach((key, index) => {
      const cell = document.getElementById(`line-total-${key}`)
      if (cell) cell.textContent = formatMoney(totals.lines[index].subtotal, pricing.currency)
    })
    this.renderTotals(totals, pricesIncludeTax)
  }

  // As admin/quotes/_totals renders them for staff.
  renderTotals(totals, pricesIncludeTax) {
    const list = document.getElementById("quote_totals")
    if (!list) return
    const pricing = this.pricingValue
    const money = (cents) => formatMoney(cents, pricing.currency)
    const back = BigInt(pricing.chargeBack || 0)
    const rows = [["Subtotal", money(totals.subtotal)]]
    const own = totals.discount - totals.share
    if (own > 0n) rows.push(["Discount", `−${money(own)}`])
    const share = (totals.share + back < totals.discount + back) ? totals.share + back : totals.discount + back
    if (share > 0n) rows.push(["Quote discount", `−${money(share)}`])
    if (back > 0n) rows.push(["Quote discount adjusted for work not done", `+${money(back)}`])
    const byLabel = new Map()
    for (const credit of pricing.credits || []) byLabel.set(credit.label, (byLabel.get(credit.label) || 0n) + BigInt(credit.amount))
    for (const [label, amount] of byLabel) rows.push([label, `−${money(amount)}`, "quote-totals-credit"])
    for (const tax of totals.taxes) {
      const rate = pricing.rates[tax.key]
      const percent = String(rate.percent).includes(".") ? String(rate.percent).replace(/\.?0+$/, "") : String(rate.percent)
      rows.push([`${rate.name} (${percent}%)${pricesIncludeTax ? " included" : ""}`, money(tax.amount)])
    }
    let total = totals.charged
    for (const credit of pricing.afterTax || []) {
      rows.push([credit.label, `${credit.sign}${money(BigInt(credit.amount))}`, "quote-totals-credit quote-totals-deposit"])
      total += BigInt(credit.signed)
    }
    rows.push(["Total", money(total), "quote-totals-total"])
    // Quiet while typing (owner, 2026-12-21): screen readers hear the saved figures, when the
    // save's list (aria-live polite) replaces this one.
    list.setAttribute("aria-live", "off")
    list.replaceChildren(...rows.map(([term, value, className]) => {
      const row = document.createElement("div")
      if (className) row.className = className
      const dt = document.createElement("dt")
      dt.textContent = term
      const dd = document.createElement("dd")
      dd.className = "money"
      dd.textContent = value
      row.append(dt, dd)
      return row
    }))
    this.syncBar()
  }

  // The phone bar's total is the Totals card's.
  syncBar() {
    const total = document.querySelector("#quote_totals .quote-totals-total dd")
    if (total && this.hasBarTotalTarget) this.barTotalTarget.textContent = total.textContent
  }

  // The figures as last saved, to put back after a refused save (#493).
  keepSaved() {
    const list = document.getElementById("quote_totals")
    this.saved = list && {
      totals: list.cloneNode(true),
      lines: Object.fromEntries(this.lineTargets.map((row) => [row.dataset.key, document.getElementById(`line-total-${row.dataset.key}`)?.textContent]))
    }
    this.syncBar()
  }

  restoreSaved() {
    if (!this.saved) return
    document.getElementById("quote_totals")?.replaceWith(this.saved.totals.cloneNode(true))
    for (const [key, text] of Object.entries(this.saved.lines)) {
      const cell = document.getElementById(`line-total-${key}`)
      if (cell && text !== undefined) cell.textContent = text
    }
    this.syncBar()
  }

  disconnect() {
    clearTimeout(this.timer)
    document.removeEventListener("visibilitychange", this.onHide)
    window.removeEventListener("pagehide", this.onPageHide)
    document.removeEventListener("turbo:before-visit", this.onBeforeVisit)
    window.removeEventListener("beforeunload", this.onBeforeUnload)
    this.flush()
  }

  // Any edit in the form, except the file field and the invoice's job-photo ticks (both are
  // added by submitting the form, see upload) and the pickers' own search boxes, which aren't
  // part of the document.
  changed(event) {
    const target = event.target
    if (target.name?.endsWith("[job_photos][]")) return this.photoTicked()
    if (target.type === "file" || !target.name || target.closest("[data-controller~=catalog-picker]")) return
    this.liveTotals()
    this.schedule()
  }

  // Ticked job photos are added by the "Add checked photos" button; until
  // then the button is live, the status says so and leaving the page asks first.
  photoTicked() {
    const ticked = this.photosTicked()
    this.element.querySelectorAll("[data-photos-add]").forEach((button) => { button.disabled = !ticked })
    if (ticked) this.setStatus("Checked photos aren't added yet")
    else if (!this.dirty && !this.saving) this.setStatus("Saved")
  }

  photosTicked() {
    return this.formTarget.querySelector(`input[name="${this.scopeValue}[job_photos][]"]:checked`) !== null
  }

  schedule() {
    if (this.uploading) return
    this.dirty = true
    this.setStatus("Unsaved changes")
    clearTimeout(this.timer)
    this.timer = setTimeout(() => this.save(), this.delayValue)
  }

  // A submit (Enter in a field) goes through the same queue as autosave, so it can't race one in
  // flight. With job photos ticked it adds them too (a normal submit, as an upload is).
  submit(event) {
    event.preventDefault()
    this.photosTicked() ? this.upload() : this.save()
  }

  // Send: save first, then go to the send page in this tab.
  async saveAndGo(event) {
    event.preventDefault()
    const link = event.currentTarget
    const href = link.href // currentTarget is gone after the await
    if (this.dirty) this.save()
    if (this.saving) link.setAttribute("aria-busy", "true") // #289: it's on its way
    await this.saving
    link.removeAttribute("aria-busy")
    // Only once everything is saved: after a conflict (another tab saved newer work) the
    // page says so and the quote stays here, so an older version can't go out.
    if (!this.dirty && !this.conflict && !this.failed) { this.leaving = true; Turbo.visit(href) }
  }

  // CAT-08: a button for a form outside the builder (re-pricing): save first, then submit that
  // form with the latest lock_version, so nothing pending is lost and a stale tab is refused.
  async saveAndSubmit(event) {
    event.preventDefault()
    const button = event.currentTarget
    const form = button.form
    if (this.dirty) this.save()
    await this.saving
    if (this.dirty || this.conflict || this.failed || !form) return
    const lock = this.formTarget.querySelector(`#${this.scopeValue}_lock_version`)
    if (lock && form.elements.lock_version) form.elements.lock_version.value = lock.value
    this.leaving = true // #289: saved; the page this submit leads to isn't held by the leave guard
    form.requestSubmit(button.isConnected ? button : undefined) // a save may have drawn the button again meanwhile
  }

  // Download PDF: save first, so the PDF has the latest.
  async download(event) {
    event.preventDefault()
    const href = event.currentTarget.href
    if (this.dirty) this.save()
    await this.saving
    window.location = href
  }

  // The invoice's payment terms (PAY-01): a custom date shows the date box; other terms show
  // the date they give (filled in by the next autosave). The disabled box isn't submitted.
  termsChanged(event) {
    const custom = event.target.value === "custom"
    const box = this.element.querySelector("[data-due-custom]")
    const fixed = this.element.querySelector("[data-due-fixed]")
    if (!box || !fixed) return
    box.hidden = !custom
    fixed.hidden = custom
    box.querySelector("input").disabled = !custom
    if (!custom) fixed.querySelector("#invoice_due_text").textContent = "…"
  }

  // Preview as client: save first, so the preview shows the latest. A new tab opens at once
  // (popup blockers allow that only during the click) and is pointed at the preview after.
  // Saves first, then opens the preview: in a new tab when the link says so (an invoice), else in
  // this one (PLT-30: a quote's, whose bar comes back here).
  async preview(event) {
    event.preventDefault()
    const href = event.currentTarget.href // currentTarget is gone after the await
    const tab = event.currentTarget.target === "_blank" ? window.open("about:blank", "_blank") : null
    if (tab) tab.opener = null
    if (this.dirty) this.save()
    await this.saving
    if (tab) tab.location = href
    else if (!this.dirty && !this.conflict && !this.failed) { this.leaving = true; Turbo.visit(href) } // as saveAndGo
  }

  addFromCatalog(event) {
    const item = event.detail
    this.addLine({
      catalog_item: item.uid, name: item.name, description: item.description || "", unit: item.unit || "",
      unit_price: item.unit_price || "", taxable: item.taxable !== false
    })
  }

  addCustom() {
    const row = this.addLine({})
    row.querySelector("[data-field=name]")?.focus()
  }

  addLine(values) {
    const key = crypto.randomUUID ? crypto.randomUUID() : `${Date.now()}-${Math.random().toString(36).slice(2)}`
    const html = this.templateTarget.innerHTML.replaceAll("NEW_KEY", key).replaceAll("NEW_INDEX", String(this.lineTargets.length))
    this.linesTarget.insertAdjacentHTML("beforeend", html)
    const row = this.lineTargets[this.lineTargets.length - 1]
    for (const [field, value] of Object.entries(values)) {
      const inputs = row.querySelectorAll(`[data-field=${field}]`)
      inputs.forEach((input) => {
        if (input.type === "checkbox") input.checked = !!value
        else if (input.type !== "hidden" || field !== "taxable") input.value = value
      })
    }
    if (values.description) row.querySelector("details")?.setAttribute("open", "")
    this.afterRowsChanged()
    return row
  }

  remove(event) {
    event.target.closest("[data-quote-builder-target=line]")?.remove()
    this.afterRowsChanged()
  }

  moveUp(event) {
    const row = event.target.closest("[data-quote-builder-target=line]")
    if (row?.previousElementSibling) row.parentNode.insertBefore(row, row.previousElementSibling)
    this.afterRowsChanged(event.target)
  }

  moveDown(event) {
    const row = event.target.closest("[data-quote-builder-target=line]")
    if (row?.nextElementSibling) row.parentNode.insertBefore(row.nextElementSibling, row)
    this.afterRowsChanged(event.target)
  }

  afterRowsChanged(focus) {
    this.renumber()
    this.liveTotals()
    this.emptyTarget.hidden = this.lineTargets.length > 0
    if (focus) focus.focus()
    this.schedule()
  }

  // quote[lines][N][field] in document order.
  renumber() {
    this.lineTargets.forEach((row, index) => {
      row.querySelectorAll("[data-field]").forEach((input) => {
        input.name = `${this.scopeValue}[lines][${index}][${input.dataset.field}]`
      })
    })
  }

  // The client picker chose someone else: reload the property choices, then save (the
  // server also resets the property and, if exemption differs, the taxes).
  clientChanged(event) {
    const url = new URL(this.propertyUrlValue, window.location.origin)
    url.searchParams.set("client", event.detail.uid)
    this.propertyTarget.src = url.toString()
    this.schedule()
  }

  // A file was chosen (or ticked photos added): submit the whole form normally, so the upload and any pending edits
  // save together and the page reloads with the attachment listed.
  upload() {
    clearTimeout(this.timer)
    this.uploading = true
    this.dirty = false
    this.setStatus("Uploading…")
    this.renumber()
    const submit = () => {
      this.formTarget.dataset.turbo = "false" // a full-page request, so the redirect shows the file
      this.formTarget.submit()
    }
    this.saving ? this.saving.then(submit) : submit()
  }

  async save() {
    clearTimeout(this.timer)
    if (this.uploading) return
    if (this.saving) {
      this.again = true
      return this.saving
    }
    this.renumber()
    const formElement = this.formTarget
    const form = new FormData(formElement)
    form.delete(`${this.scopeValue}[attachments][]`)
    form.delete(`${this.scopeValue}[job_photos][]`)
    form.delete("_method")
    const body = new URLSearchParams(form)
    const fits = new Blob([body.toString()]).size < KEEPALIVE_LIMIT
    this.dirty = false
    this.setStatus("Saving…")
    // keepalive whenever it fits, so a save in flight survives the page being closed or killed.
    this.saving = fetch(formElement.action, {
      method: "PATCH",
      body,
      keepalive: fits,
      credentials: "same-origin",
      headers: { Accept: "text/vnd.turbo-stream.html", "X-CSRF-Token": document.querySelector("meta[name=csrf-token]")?.content }
    }).then(async (response) => {
      // Apply the new lock_version now: the stream renders on the next frame, after a queued
      // save would already have read the old one.
      const lockVersion = response.headers.get("X-Lock-Version")
      const lockField = formElement.querySelector(`#${this.scopeValue}_lock_version`)
      if (lockVersion && lockField) lockField.value = lockVersion
      const isStream = (response.headers.get("Content-Type") || "").includes("turbo-stream")
      const stream = await response.text()
      // The builder may have been left meanwhile (another quote has the same target ids).
      if (!formElement.isConnected) return
      if (stream && isStream && !response.redirected) Turbo.renderStreamMessage(stream)
      // PLT-28: the saved figures, once the stream has drawn them, are the ones to keep; typed on
      // meanwhile, the live ones follow again. A refused save puts the last saved back.
      requestAnimationFrame(() => requestAnimationFrame(() => {
        if (response.ok && isStream && !response.redirected) {
          this.keepSaved()
          if (this.dirty || this.saving) this.liveTotals() // typed on since: what's on screen leads
        } else if (response.status === 422) {
          this.restoreSaved()
        }
      }))
      this.conflict = response.status === 409
      this.failed = !response.ok && !this.conflict
      if (response.ok && isStream && !response.redirected) {
        this.retryDelay = null
        this.setStatus(this.dirty ? "Unsaved changes" : "Saved")
      } else if (this.conflict) {
        this.setStatus("Not saved", "error")
      } else if (response.status === 422 && isStream) {
        this.dirty = true
        this.setStatus("Not saved: fix the errors above", "error")
      } else if (response.status >= 500) {
        this.dirty = true
        this.retry("Couldn't save. Retrying…")
      } else {
        // Signed out, terms to accept, the business suspended, a stale page: a sign-in page or
        // a redirect came back instead of the builder's answer.
        this.failed = true
        this.dirty = true
        this.setStatus("Not saved: you may be signed out. Sign in in another tab, then keep editing.", "error")
      }
    }).catch(() => {
      this.dirty = true
      this.retry("Offline: will retry")
    }).finally(() => {
      this.saving = null
      if (this.again) {
        this.again = false
        // Returned, so anyone awaiting this save (Preview) also waits for the queued one.
        return this.save()
      }
    })
    return this.saving
  }

  // Work that isn't safely saved yet: edits waiting, a save in flight, or one that was refused.
  unsaved() { return this.dirty || !!this.saving || this.failed || this.conflict }

  async leaveAfterSave(url) {
    if (this.dirty) this.save()
    await this.saving
    if (!this.unsaved() || window.confirm("Your changes aren't saved. Leave anyway?")) {
      this.leaving = true
      this.dirty = false
      clearTimeout(this.timer)
      Turbo.visit(url)
    }
  }

  // Leaving or hiding the page: save what's pending now (with keepalive, like every save).
  flush() {
    if (this.dirty) this.save()
  }

  // Tries again later, waiting longer each time (up to a minute).
  retry(text) {
    this.setStatus(text, "error")
    this.retryDelay = Math.min((this.retryDelay || 2500) * 2, 60000)
    clearTimeout(this.timer)
    this.timer = setTimeout(() => this.save(), this.retryDelay)
  }

  // The header's status shows it; the one by "Changes save as you go" repeats it, except a
  // failure, which it points up to instead of saying "Not saved" a second time (#590). State
  // "error" colours both (#289), so a failure doesn't look like "Saved".
  setStatus(text, state = "ok") {
    this.statusTargets.forEach((target, index) => {
      target.textContent = index > 0 && state === "error" ? "not saved yet, see the top of the page" : text
      target.dataset.state = state
    })
  }
}
