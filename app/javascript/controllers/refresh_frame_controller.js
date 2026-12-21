import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static values = { interval: { type: Number, default: 5000 }, url: String }

  connect() {
    this.pending = true
    this.beforeRender = event => {
      if (event.target !== this.element) return
      this.pending = !!event.detail.newFrame.dataset.controller?.split(/\s+/).includes("refresh-frame")
      this.schedule()
    }
    this.visibilityChanged = () => this.schedule()
    this.element.addEventListener("turbo:before-frame-render", this.beforeRender)
    document.addEventListener("visibilitychange", this.visibilityChanged)
    this.schedule()
  }

  schedule() {
    clearTimeout(this.timer)
    if (!this.pending || document.hidden) return

    this.timer = setTimeout(() => {
      if (this.element.src) this.element.reload()
      else this.element.src = this.urlValue || window.location.href
    }, this.intervalValue)
  }

  disconnect() {
    clearTimeout(this.timer)
    this.element.removeEventListener("turbo:before-frame-render", this.beforeRender)
    document.removeEventListener("visibilitychange", this.visibilityChanged)
  }
}
