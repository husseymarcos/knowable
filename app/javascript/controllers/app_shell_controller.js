import { Controller } from "@hotwired/stimulus"
import { mountAppShell } from "ui/shell"
import { mountNavigation } from "ui/navigation"

export default class extends Controller {
  connect() {
    if (document.documentElement.hasAttribute("data-turbo-preview")) return
    this.behaviors = [mountAppShell(this.element), mountNavigation()]
    this.beforeCache = () => this.destroy()
    document.addEventListener("turbo:before-cache", this.beforeCache)
  }

  disconnect() {
    this.destroy()
    document.removeEventListener("turbo:before-cache", this.beforeCache)
  }

  destroy() {
    this.behaviors?.forEach(behavior => behavior.destroy())
    this.behaviors = []
  }
}
