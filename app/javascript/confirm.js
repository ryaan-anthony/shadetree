import { Turbo } from "@hotwired/turbo-rails"

// data-turbo-confirm="Delete this client?" opens the kit's confirm dialog
// (components/_confirm_dialog) instead of the browser's window.confirm.
// Optional: data-turbo-confirm-button="Delete client" names the confirm button, and
// data-turbo-confirm-variant="destructive" makes it solid red; otherwise it's the Primary (PLT-14).
// PLT-25: the title names the action: the message's opening question ("Delete this client?"),
// with the rest under it, or data-turbo-confirm-title when the message doesn't open with one.
// Turbo hands links with data-turbo-method a generated form, not the link, so remember
// which element the user activated to read its data-turbo-confirm-button.
let lastTrigger = null
document.addEventListener("click", (event) => {
  lastTrigger = event.target.closest?.("[data-turbo-confirm]") || null
}, true)

function confirmWithDialog(message, element, submitter) {
  const dialog = document.getElementById("confirm-dialog")
  if (!dialog) return Promise.resolve(window.confirm(message))

  const sources = [ submitter, lastTrigger, element ]
  const label = sources.map((el) => el?.dataset?.turboConfirmButton).find(Boolean)
  const variant = sources.map((el) => el?.dataset?.turboConfirmVariant).find(Boolean)
  // The confirm's own title before the last click's: a stale trigger never names another's action.
  const titleSources = [ submitter, element, lastTrigger ]
  const [ title, body ] = titled(message, titleSources.map((el) => el?.dataset?.turboConfirmTitle).find(Boolean))
  const heading = dialog.querySelector("[data-confirm-title]")
  heading.textContent = title || heading.dataset.defaultTitle
  const button = dialog.querySelector("[data-confirm-button]")
  dialog.querySelector("[data-confirm-message]").textContent = body
  button.textContent = label || "Confirm"
  button.className = variant === "destructive" ? button.dataset.destructiveClass : button.dataset.primaryClass
  dialog.showModal()

  return new Promise((resolve) => {
    dialog.addEventListener("close", () => resolve(dialog.returnValue === "confirm"), { once: true })
  })
}

// [title, the rest]: the given title and the message (without the title when it opens with it, as
// one with a name in its question does), else the message's opening question.
function titled(message, title) {
  if (title) return [ title, message.startsWith(title) ? message.slice(title.length).trim() : message ]
  const question = message.match(/^(.+?\?)(?:\s+([\s\S]*))?$/s)
  return question ? [ question[1], question[2] || "" ] : [ null, message ]
}

if (Turbo.config?.forms) {
  Turbo.config.forms.confirm = confirmWithDialog
} else {
  Turbo.setConfirmMethod(confirmWithDialog)
}
