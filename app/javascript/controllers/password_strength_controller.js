import { Controller } from "@hotwired/stimulus"

// Rough, friendly strength guidance for new passwords. Length matters most; the server
// enforces the minimum.
export default class extends Controller {
  static targets = ["input", "bar", "label", "status"]
  // PLT-24: the words, in the page's language (devise/shared/_password_field)
  static values = { words: { type: Object, default: { ok: "OK", good: "Good", strong: "Strong", more: { one: "%{count} more to go", other: "%{count} more to go" }, long_enough: "Password is long enough." } } }

  connect() {
    this.update()
  }

  update() {
    const value = this.inputTarget.value
    const min = Number(this.inputTarget.getAttribute("minlength") || 10)
    const score = this.score(value, min)
    const words = this.wordsValue
    const labels = ["", "", words.ok, words.good, words.strong]
    const colors = ["", "bg-danger", "bg-warning", "bg-canopy-600", "bg-canopy"]

    this.barTargets.forEach((bar, index) => {
      bar.className = `flex-1 rounded-full ${index < score ? colors[score] : "bg-line"}`
    })
    // #485: too short says how many more characters it needs
    const missing = min - value.length
    this.labelTarget.textContent = score === 1 ? this.more(words.more, missing) : labels[score]
    // Screen readers hear it once, on reaching the minimum, not a count on every key.
    const longEnough = score >= 2
    if (this.hasStatusTarget && longEnough !== this.wasLongEnough) this.statusTarget.textContent = longEnough ? words.long_enough : ""
    this.wasLongEnough = longEnough
  }

  // "Falta 1 carácter" / "Faltan 5 caracteres": the page language's plural rule picks the form.
  more(forms, count) {
    const rule = new Intl.PluralRules(document.documentElement.lang || "en").select(count)
    return (forms[rule] || forms.other).replace("%{count}", count)
  }

  score(value, min) {
    if (value.length === 0) return 0
    if (value.length < min) return 1
    const kinds = [/[a-z]/, /[A-Z]/, /\d/, /[^A-Za-z0-9]/].filter((re) => re.test(value)).length
    const unique = new Set(value).size
    if (unique < 5) return 2
    if (value.length >= min + 6 || (value.length >= min + 2 && kinds >= 3)) return 4
    if (value.length >= min + 2 || kinds >= 3) return 3
    return 2
  }
}
