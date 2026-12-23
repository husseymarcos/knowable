import { Controller } from "@hotwired/stimulus"
import { mountLanding } from "ui/landing"
import { mountNovaStars } from "ui/nova-star"
import { mountWeekSentence } from "ui/week-sentence"
import { mountNovaDemos } from "ui/nova-demos"

export default class extends Controller {
  connect() {
    if (document.documentElement.hasAttribute("data-turbo-preview")) return
    this.behaviors = [mountLanding, mountNovaStars, mountWeekSentence, mountNovaDemos].map(mount => mount(this.element))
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
