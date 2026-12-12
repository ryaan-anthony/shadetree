import { Controller } from "@hotwired/stimulus"

// JOB-01: the job form's lines. An item picked in the shared catalog picker becomes a new line
// with the item's values (all still editable); "Add item" (nested-fields) adds a blank one.
// #652: a new job shows its running total (quantity × price, before tax) as lines change.
// Worked in whole cents with BigInt, rounding half up like the server, so it's never a float.
export default class extends Controller {
  static targets = ["total"]
  static values = { currency: String }

  connect() {
    this.update()
  }

  addFromCatalog({ detail: item }) {
    const template = this.element.querySelector("template[data-kind=line]")
    const anchor = this.element.querySelector("[data-nested-fields-target=anchor]")
    if (!template || !anchor) return
    anchor.insertAdjacentHTML("beforebegin", template.innerHTML.replace(/NEW_RECORD/g, `${Date.now()}${Math.floor(Math.random() * 1000)}`))
    const row = anchor.previousElementSibling
    const set = (field, value) => {
      const input = row.querySelector(`[data-line-field=${field}]`)
      if (input) input.value = value ?? ""
    }
    set("catalog", item.uid)
    set("name", item.name)
    set("description", item.description)
    set("unit", item.unit)
    set("price", item.unit_price)
    set("quantity", "1")
    const taxable = row.querySelector("[data-line-field=taxable]")
    if (taxable) taxable.checked = item.taxable !== false
    row.querySelector("[data-line-field=quantity]")?.focus()
    this.update()
  }

  update() {
    if (!this.hasTotalTarget) return
    let cents = 0n
    this.element.querySelectorAll("[data-nested-fields-target=row]").forEach((row) => {
      if (row.hidden || row.closest("template")) return
      const quantity = decimal(row.querySelector("[data-line-field=quantity]")?.value)
      const price = decimal(row.querySelector("[data-line-field=price]")?.value)
      if (!quantity || !price) return
      // price × 100 × quantity, both scaled by 10^scale, back to cents rounding half up
      const scale = 10n ** BigInt(price.places + quantity.places)
      const raw = price.value * 100n * quantity.value
      cents += (raw >= 0n ? raw + scale / 2n : raw - scale / 2n) / scale
    })
    const format = new Intl.NumberFormat("en-US", { style: "currency", currency: this.currencyValue || "USD" })
    this.totalTarget.textContent = format.format(Number(cents) / 100)
  }
}

// "1,234.50" → { value: 123450n, places: 2 }; anything else that isn't a number → null.
function decimal(text) {
  const match = (text || "").replace(/[\s,$]/g, "").match(/^(-?)(\d*)(?:\.(\d{0,6}))?$/)
  if (!match || (match[2] === "" && !match[3])) return null
  const fraction = match[3] || ""
  return { value: BigInt(`${match[1]}${match[2] || "0"}${fraction}`), places: fraction.length }
}
