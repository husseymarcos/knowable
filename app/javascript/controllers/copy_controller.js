import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static values = { text: String }

  copy() {
    navigator.clipboard.writeText(this.textValue).then(() => {
      const original = this.element.textContent
      this.element.textContent = document.documentElement.lang === "es" ? "Copiado" : "Copied"
      setTimeout(() => { this.element.textContent = original }, 1500)
    })
  }

  copyAndSubmit(event) {
    event.preventDefault()
    navigator.clipboard.writeText(this.textValue).catch(() => {}).finally(() => {
      this.element.closest("form").requestSubmit()
    })
  }
}
