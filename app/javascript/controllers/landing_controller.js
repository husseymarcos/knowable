import { Controller } from "@hotwired/stimulus"
import { mountLanding } from "ui/landing"
import { mountLessonLab } from "ui/lesson-lab"

export default class extends Controller {
  connect() {
    if (document.documentElement.hasAttribute("data-turbo-preview")) return
    this.behaviors = [mountLanding(this.element), mountLessonLab(this.element)]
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
