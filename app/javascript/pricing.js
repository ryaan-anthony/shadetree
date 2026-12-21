// PLT-28: Pricing::DocumentTotals (PLT-08), in the browser, so a builder's totals keep up with
// typing before the autosave returns (owner, 2026-12-19; bug #728). The saved figures always win:
// the save's answer replaces what this shows. Exact: money is BigInt cents, quantities, percents
// and weights are exact decimals, and every rounding is the server's (half up, at the same steps,
// ADR 0013). Keep it in step with app/models/pricing/document_totals.rb and Money#allocate;
// test/system/builder_totals_test.rb checks the two agree.
//
// documentTotals({ lines, discount, pricesIncludeTax, share, prior })
//   lines:    [{ quantity: "1.5", unitPrice: 1234n, discount: { kind: "percent"|"amount", value: "10" | 500n },
//               taxRates: ["State|6.25"], share: 0n, credit: false, fixedTax: { "State|6.25": 12n } }]
//   discount: the document's own, as a line's
//   share:    [[["State|6.25"], 5000n]] (an invoice's applied quote discount, by rates)
//   prior:    { "State|6.25": [baseCents, taxCents] } (tax on earlier invoices)
//   rates:    { "State|6.25": "6.25" } (each key's percent)
// returns { lines: [{ amount, discount, subtotal, taxable }], subtotal, discount, share,
//           creditTotal, taxes: [{ key, base, amount }], charged } (BigInt cents)

const ZERO = 0n
const max = (a, b) => (a > b ? a : b)
const min = (a, b) => (a < b ? a : b)

// An exact decimal ("12.5", "-3", "0.0001") as [numerator, denominator].
export function decimal(text) {
  const match = String(text).trim().match(/^(-?)(\d*)(?:\.(\d*))?$/)
  if (!match || (match[2] === "" && !match[3])) return null
  const fraction = match[3] || ""
  const n = BigInt((match[2] || "0") + fraction) * (match[1] ? -1n : 1n)
  return [n, 10n ** BigInt(fraction.length)]
}

// n / d rounded half away from zero (BigDecimal::ROUND_HALF_UP).
function roundDiv(n, d) {
  if (d < ZERO) { n = -n; d = -d }
  const sign = n < ZERO ? -1n : 1n
  const a = n < ZERO ? -n : n
  return sign * ((2n * a + d) / (2n * d))
}

// Floor of n / d (toward minus infinity, as BigDecimal#floor).
function floorDiv(n, d) {
  if (d < ZERO) { n = -n; d = -d }
  const q = n / d
  return n % d !== ZERO && n < ZERO ? q - 1n : q
}

// Money * decimal factor: rounded once (Money#*).
function times(cents, [n, d]) { return roundDiv(cents * n, d) }

// Money#allocate: parts that add up exactly; leftover cents to the largest fractions, then the first.
export function allocate(cents, weights) {
  const ws = weights.map((w) => (Array.isArray(w) ? w : [BigInt(w), 1n]))
  const lcd = ws.reduce((acc, [, d]) => (acc % d === ZERO ? acc : acc * d), 1n)
  const ints = ws.map(([n, d]) => n * (lcd / d))
  const total = ints.reduce((a, b) => a + b, ZERO)
  if (total === ZERO) return ws.map(() => ZERO)
  const floors = ints.map((w) => floorDiv(cents * w, total))
  const fractions = ints.map((w, i) => cents * w - floors[i] * total) // over total
  let remainder = cents - floors.reduce((a, b) => a + b, ZERO)
  const order = fractions.map((f, i) => i).sort((a, b) => (fractions[b] > fractions[a] ? 1 : fractions[b] < fractions[a] ? -1 : a - b))
  const step = remainder > ZERO ? 1n : -1n
  for (const index of order) {
    if (remainder === ZERO) break
    floors[index] += step
    remainder -= step
  }
  return floors
}

function discountFor(discount, amount) {
  if (!discount || amount <= ZERO) return ZERO
  const off = discount.kind === "percent" ? times(amount, divide(decimal(discount.value), [100n, 1n])) : BigInt(discount.value)
  return min(off, amount)
}

const divide = ([n1, d1], [n2, d2]) => [n1 * d2, d1 * n2]

export function documentTotals({ lines: rawLines, discount: documentDiscount, pricesIncludeTax = false, share = [], prior = {}, rates = {} }) {
  const amounts = rawLines.map((line) => times(BigInt(line.unitPrice), decimal(line.quantity)))
  const lineDiscounts = rawLines.map((line, i) => {
    const off = discountFor(line.discount, amounts[i])
    const lineShare = BigInt(line.share || 0)
    return lineShare > ZERO && amounts[i] > ZERO ? off + min(lineShare, amounts[i] - off) : off
  })
  const subtotals = amounts.map((amount, i) => amount - lineDiscounts[i])
  const subtotal = rawLines.reduce((sum, line, i) => (line.credit ? sum : sum + subtotals[i]), ZERO)
  const creditTotal = rawLines.reduce((sum, line, i) => (line.credit ? sum + subtotals[i] : sum), ZERO)
  const own = min(discountFor(documentDiscount, subtotal), max(subtotal, ZERO))
  const spread = allocate(own, rawLines.map((line, i) => (line.credit ? ZERO : subtotals[i])))
  const taxable = subtotals.map((amount, i) => amount - spread[i])
  const shareParts = share.filter(([, amount]) => BigInt(amount) !== ZERO).map(([keys, amount]) => [keys, BigInt(amount)])
  const shareTotal = shareParts.reduce((sum, [, amount]) => sum + amount, ZERO)

  const taxedLines = rawLines.concat(shareParts.map(([keys, amount]) => ({ quantity: "1", unitPrice: -amount, taxRates: keys, credit: true })))
  const taxed = taxable.concat(shareParts.map(([, amount]) => -amount))
  const order = [...new Set(taxedLines.flatMap((line) => line.taxRates || []))]
  const percent = (key) => decimal(rates[key])
  let taxes
  if (pricesIncludeTax) {
    const amountsBy = new Map(order.map((key) => [key, ZERO]))
    const basesBy = new Map(order.map((key) => [key, ZERO]))
    const rest = []
    taxedLines.forEach((line, i) => {
      if (!line.fixedTax) return rest.push(i)
      for (const key of new Set(line.taxRates || [])) {
        const tax = BigInt(line.fixedTax[key] || 0)
        amountsBy.set(key, amountsBy.get(key) - tax)
        basesBy.set(key, basesBy.get(key) + taxed[i] + tax)
      }
    })
    const groups = new Map()
    for (const i of rest) {
      const keys = [...new Set(taxedLines[i].taxRates || [])]
      if (!keys.length) continue
      const id = keys.join("\u0000")
      if (!groups.has(id)) groups.set(id, { keys, indexes: [] })
      groups.get(id).indexes.push(i)
    }
    for (const { keys, indexes } of groups.values()) {
      const gross = indexes.reduce((sum, i) => sum + taxed[i], ZERO)
      const combined = keys.map(percent).reduce(([n1, d1], [n2, d2]) => [n1 * d2 + n2 * d1, d1 * d2], [0n, 1n])
      // gross / (1 + combined / 100), rounded half up
      const net = roundDiv(gross * 100n * combined[1], 100n * combined[1] + combined[0])
      allocate(gross - net, keys.map(percent)).forEach((part, j) => {
        amountsBy.set(keys[j], amountsBy.get(keys[j]) + part)
        basesBy.set(keys[j], basesBy.get(keys[j]) + net)
      })
    }
    taxes = order.map((key) => ({ key, base: basesBy.get(key), amount: amountsBy.get(key) }))
  } else {
    taxes = order.map((key) => {
      const base = taxedLines.reduce((sum, line, i) => ((line.taxRates || []).includes(key) ? sum + taxed[i] : sum), ZERO)
      const [priorBase, priorTax] = (prior[key] || [0, 0]).map(BigInt)
      const amount = max(times(base + priorBase, divide(percent(key), [100n, 1n])) - priorTax, ZERO)
      return { key, base, amount }
    })
  }
  const discount = own + shareTotal
  const afterDiscount = subtotal - discount + creditTotal
  const taxTotal = taxes.reduce((sum, tax) => sum + tax.amount, ZERO)
  return {
    lines: rawLines.map((line, i) => ({ amount: amounts[i], discount: lineDiscounts[i], subtotal: subtotals[i], taxable: taxable[i] })),
    subtotal, discount, share: shareTotal, creditTotal, taxes,
    charged: pricesIncludeTax ? afterDiscount : afterDiscount + taxTotal
  }
}

// "$1,234.50", "-$3.00", as Money#format.
export function formatMoney(cents, { symbol = "$", exponent = 2 } = {}) {
  const negative = cents < ZERO
  const abs = negative ? -cents : cents
  const unit = 10n ** BigInt(exponent)
  const whole = (abs / unit).toString().replace(/\B(?=(\d{3})+(?!\d))/g, ",")
  const fraction = exponent ? "." + (abs % unit).toString().padStart(exponent, "0") : ""
  return `${negative ? "-" : ""}${symbol}${whole}${fraction}`
}
