import { Controller } from "@hotwired/stimulus"

// Reloads a frame until its content stops asking for it. An idle frame waits for a form
// inside it to bring back content that does. A frame with a signature URL instead polls
// that endpoint and reloads only when the signature it was rendered with changes.
export default class extends Controller {
  static values = { interval: { type: Number, default: 5000 }, url: String, signature: String, signatureUrl: String, idle: Boolean }

  connect() {
    this.pending = !this.idleValue
    this.beforeRender = event => {
      if (event.target !== this.element) return
      this.pending = !!event.detail.newFrame.dataset.controller?.split(/\s+/).includes("refresh-frame")
      this.keepDrafts(event.detail.newFrame)
      this.schedule()
    }
    this.visibilityChanged = () => this.schedule()
    this.element.addEventListener("turbo:before-frame-render", this.beforeRender)
    document.addEventListener("visibilitychange", this.visibilityChanged)
    this.schedule()
  }

  schedule() {
    clearTimeout(this.timer)
    if (!this.isConnected || !this.pending || document.hidden) return

    this.timer = setTimeout(() => this.tick(), this.intervalValue)
  }

  tick() {
    if (this.hasSignatureUrlValue) this.checkSignature()
    else this.reloadFrame()
  }

  reloadFrame() {
    if (this.element.src) this.element.reload()
    else this.element.src = this.urlValue || window.location.href
  }

  async checkSignature() {
    if (document.hidden) return

    try {
      const response = await fetch(this.signatureUrlValue, { headers: { Accept: "application/json" } })
      if (!response.ok) return this.schedule()

      const { signature } = await response.json()
      if (!this.isConnected) return
      if (signature && signature !== this.signatureValue) {
        this.signatureValue = signature
        this.reloadFrame()
        return
      }
    } catch {
      // Keep polling through temporary connection failures.
    }
    this.schedule()
  }

  // Whatever the student is still typing elsewhere in the frame outlives the reload.
  keepDrafts(newFrame) {
    this.element.querySelectorAll("textarea[id]").forEach(field => {
      const next = field.value !== field.defaultValue && newFrame.querySelector(`#${CSS.escape(field.id)}`)
      if (next) next.value = field.value
    })
    const field = document.activeElement
    if (!field?.id || !field.matches("textarea") || !this.element.contains(field)) return
    const { id, selectionStart, selectionEnd } = field
    this.element.addEventListener("turbo:frame-render", () => {
      const next = this.element.querySelector(`#${CSS.escape(id)}`)
      next?.focus({ preventScroll: true })
      next?.setSelectionRange(selectionStart, selectionEnd)
    }, { once: true })
  }

  disconnect() {
    clearTimeout(this.timer)
    this.element.removeEventListener("turbo:before-frame-render", this.beforeRender)
    document.removeEventListener("visibilitychange", this.visibilityChanged)
  }
}
