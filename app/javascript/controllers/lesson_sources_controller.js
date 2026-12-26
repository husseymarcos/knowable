import { Controller } from "@hotwired/stimulus"

// Loads the saved sources snapshot on first open, so a normal lesson open
// neither renders the snapshot nor parses its citations.
export default class extends Controller {
  static targets = ["frame", "fallback"]
  static values = { url: String }

  connect() {
    if (this.hasFallbackTarget) this.fallbackTarget.hidden = true
    this.toggled = () => { if (this.element.open) this.load() }
    this.element.addEventListener("toggle", this.toggled)
    if (this.element.open) this.load()
  }

  disconnect() {
    this.element.removeEventListener("toggle", this.toggled)
  }

  load() {
    if (!this.hasFrameTarget || this.loaded) return
    if (this.frameTarget.querySelector(".lesson-source-snapshot")) {
      this.loaded = true
      return
    }
    this.loaded = true
    this.frameTarget.src = this.urlValue
  }
}
