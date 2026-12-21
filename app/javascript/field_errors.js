// PLT-27: on staff pages, a field's problem shows as the kit's error under the field, never as
// the browser's bubble (owner, 2026-12-19):
//   - a bad format (an email, a number out of range) shows when you leave the field;
//   - an empty required field shows only when you submit;
//   - on submit, every problem shows under its field, the first one gets the focus, and a screen
//     reader hears how many there are.
// The browser still checks the form and blocks the submit; this cancels its bubble (the
// "invalid" event) and writes the error the way the server does (components/_field: an
// .error-text with the field's id + "_error", aria-invalid, aria-describedby). An error shows
// until the field is right. Errors from the server are left as they are unless the field gets a
// new one here. The words and the icon come from <template id="field-error"> in the layout.
let batch = []
let timer = null

function template() {
  return document.getElementById("field-error")
}

function staffControl(target) {
  return target instanceof Element && target.form && target.closest(".staff") && template()
}

function fill(text, values) {
  return (text || "").replace(/%\{(\w+)\}/g, (_, key) => values[key] ?? "")
}

function labelText(input) {
  const label = input.id && document.querySelector(`label[for="${CSS.escape(input.id)}"]`)
  if (label) {
    const copy = label.cloneNode(true)
    copy.querySelectorAll(".label-optional, .label-required, .sr-only").forEach((node) => node.remove())
    const text = copy.textContent.trim()
    if (text) return text
  }
  const check = input.closest("label.check")
  if (check) return (check.querySelector(".font-medium") || check).textContent.trim()
  return input.getAttribute("aria-label") || input.name
}

// The words for an input's problem, or null. withMissing: whether an empty required field counts.
function problem(input, withMissing) {
  const validity = input.validity
  if (validity.valid) return null
  const words = template().dataset
  const values = { label: labelText(input) }
  // A missing choice a control reports itself (the client picker's): like an empty field.
  if (validity.customError) return "fieldRequired" in input.dataset && !withMissing ? null : input.validationMessage
  if (validity.valueMissing) return withMissing ? fill(words.blank, values) : null
  if (validity.typeMismatch && input.type === "email") return fill(words.email, values)
  if (validity.typeMismatch && input.type === "url") return fill(words.url, values)
  if (validity.rangeUnderflow) return fill(words.min, { ...values, count: input.min })
  if (validity.rangeOverflow) return fill(words.max, { ...values, count: input.max })
  if (validity.tooShort) return fill(words.tooShort, { ...values, count: input.minLength })
  if (validity.tooLong) return fill(words.tooLong, { ...values, count: input.maxLength })
  if (validity.patternMismatch && input.title) return input.title
  return fill(words.invalid, values)
}

function errorId(input) {
  return `${input.type === "radio" ? input.name : input.id || input.name}_error` // a radio group has one
}

function describe(input, id, add) {
  const ids = (input.getAttribute("aria-describedby") || "").split(/\s+/).filter((token) => token && token !== id)
  if (add) ids.unshift(id)
  ids.length ? input.setAttribute("aria-describedby", ids.join(" ")) : input.removeAttribute("aria-describedby")
}

function place(input, error) {
  const field = input.closest(".field") || input.closest("fieldset")
  if (field) field.append(error)
  else (input.closest("label.check") || input).after(error)
}

function show(input, text) {
  let error = document.getElementById(errorId(input))
  if (!error) {
    error = document.createElement("p")
    error.className = "error-text"
    error.id = errorId(input)
    place(input, error)
  }
  error.dataset.fromBrowser = ""
  error.replaceChildren(template().content.cloneNode(true), document.createTextNode(text))
  input.setAttribute("aria-invalid", "true")
  describe(input, error.id, true)
}

export function clearFieldError(input) {
  const error = document.getElementById(errorId(input))
  if (!error || !("fromBrowser" in error.dataset)) return
  error.remove()
  input.removeAttribute("aria-invalid")
  describe(input, error.id, false)
}

function say(text) {
  const status = document.getElementById("field-errors-status")
  if (!status) return
  status.textContent = ""
  requestAnimationFrame(() => { status.textContent = text })
}

function announce(count) {
  const words = template().dataset
  say(count === 1 ? words.one : fill(words.other, { count }))
}

// The browser blocks a submit with problems and fires "invalid" on each, in order: show them all.
document.addEventListener("invalid", (event) => {
  const input = event.target
  if (!staffControl(input)) return
  event.preventDefault() // no bubble
  if (input.type === "radio" && batch.some((other) => other.type === "radio" && other.name === input.name && other.form === input.form)) return
  batch.push(input)
  clearTimeout(timer)
  timer = setTimeout(() => {
    const inputs = batch
    batch = []
    inputs.forEach((each) => show(each, problem(each, true)))
    inputs[0]?.focus()
    announce(inputs.length)
  })
}, true)

// A bad format shows on leaving the field; an empty required one waits for the submit.
document.addEventListener("focusout", ({ target }) => {
  if (!staffControl(target) || !target.willValidate) return
  const text = problem(target, false)
  if (text && document.getElementById(errorId(target))?.textContent !== text) {
    show(target, text)
    say(text) // the field's described by it too, but the focus has moved on
  } else if (!text && target.validity.valid) clearFieldError(target)
})

// Once shown, an error goes as soon as the field is right.
for (const type of ["input", "change"]) {
  document.addEventListener(type, ({ target }) => {
    if (staffControl(target) && target.validity?.valid) clearFieldError(target)
  })
}
