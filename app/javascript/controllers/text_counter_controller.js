import { Controller } from "@hotwired/stimulus"

// NTF-08: says when a text is nearly full, and when it'll be sent as several. A text holds 160
// characters (153 in each part of a longer one), or 70 (67) with any its alphabet lacks, like emoji.
const PLAIN = /^[@£$¥èéùìòÇ\nØø\rÅåΔ_ΦΓΛΩΠΨΣΘΞÆæßÉ !"#¤%&'()*+,\-./0-9:;<=>?¡A-ZÄÖÑÜ§¿a-zäöñüà^{}\\[~\]|€]*$/
const TWO = /[\^{}\\[~\]|€]/g
const NEARLY = 40

export default class extends Controller {
  static targets = ["box", "output"]

  connect() {
    this.count()
  }

  count() {
    const text = this.boxTarget.value.trim()
    const plain = PLAIN.test(text)
    const length = text.length + (plain ? (text.match(TWO) || []).length : 0)
    const [one, each] = plain ? [160, 153] : [70, 67]
    let words = ""
    if (length > one) words = `${text.length} characters, sent as ${Math.ceil(length / each)} texts`
    else if (one - length <= NEARLY) words = `${one - length} left in this text`
    if (this.outputTarget.textContent !== words) this.outputTarget.textContent = words
  }
}
