import { Controller } from "@hotwired/stimulus"

// Fills a slider's track up to its thumb and shows the current value.
export default class extends Controller {
  static targets = ["input", "output"]
  static values = { unit: { type: String, default: "min" } }

  connect() {
    this.update()
  }

  update() {
    const { min, max, value } = this.inputTarget
    this.inputTarget.style.setProperty("--range-value", (value - min) / (max - min))
    if (this.hasOutputTarget) this.outputTarget.textContent = `${value} ${this.unitValue}`
  }
}
