import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static values = { delay: { type: Number, default: 3000 } }

  connect() {
    if (this.delayValue <= 0) return

    this.timeout = setTimeout(() => this.dismiss(), this.delayValue)
  }

  dismiss() {
    clearTimeout(this.timeout)
    this.timeout = null
    this.element.classList.add("dismissing")
    this.removeTimeout = setTimeout(() => this.element.remove(), 200)
  }

  disconnect() {
    clearTimeout(this.timeout)
    clearTimeout(this.removeTimeout)
  }
}
