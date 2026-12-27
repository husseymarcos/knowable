import { Controller } from "@hotwired/stimulus"
import { Turbo } from "@hotwired/turbo-rails"

export default class extends Controller {
  static targets = ["bar", "remaining", "track"]
  static values = { startedAt: String, duration: Number, statusUrl: String }

  connect() {
    this.connected = true
    this.update()
    this.progressTimer = setInterval(() => this.update(), 1000)
    if (this.hasStatusUrlValue) {
      this.initialStatusTimer = setTimeout(() => this.checkStatus(), 1000)
      this.statusTimer = setInterval(() => this.checkStatus(), 1500)
    }
  }

  disconnect() {
    this.connected = false
    clearInterval(this.progressTimer)
    clearInterval(this.statusTimer)
    clearTimeout(this.initialStatusTimer)
  }

  async checkStatus() {
    try {
      const response = await fetch(this.statusUrlValue, { headers: { Accept: "application/json" } })
      if (!response.ok || !this.connected) return

      const { done, url } = await response.json()
      if (done && this.connected) Turbo.visit(url, { action: "replace" })
    } catch {
      // Keep showing progress through temporary connection failures.
    }
  }

  update() {
    const elapsed = Date.now() - Date.parse(this.startedAtValue)
    const progress = Math.max(8, Math.min(92, Math.round(elapsed / this.durationValue * 100)))
    const secondsLeft = Math.max(0, Math.ceil((this.durationValue - elapsed) / 15000) * 15)

    this.barTarget.style.transform = `scaleX(${progress / 100})`
    this.trackTarget.setAttribute("aria-valuenow", progress)
    const copy = this.remainingTarget.dataset
    this.remainingTarget.textContent = secondsLeft
      ? (secondsLeft < 60 ? copy.seconds : copy.minutes).replace("%{count}", secondsLeft < 60 ? secondsLeft : Math.ceil(secondsLeft / 60))
      : copy.finished
  }
}
