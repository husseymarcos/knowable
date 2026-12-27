import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static values = { text: String }

  disconnect() {
    clearTimeout(this.copyTimer)
  }

  copy() {
    this.originalText ??= this.element.textContent
    navigator.clipboard.writeText(this.textValue).then(() => {
      this.element.textContent = document.documentElement.lang === "es" ? "Copiado" : "Copied"
      clearTimeout(this.copyTimer)
      this.copyTimer = setTimeout(() => {
        this.element.textContent = this.originalText
        this.originalText = null
      }, 1500)
    })
  }

  copyAndSubmit(event) {
    event.preventDefault()
    navigator.clipboard.writeText(this.textValue).catch(() => {}).finally(() => {
      this.element.closest("form").requestSubmit()
    })
  }
}
