import { Controller } from "@hotwired/stimulus"

// The course page takes its accent from --hue on the wrapper. Turbo replaces
// only the aside, so reapply the hue whenever the aside is mounted.
export default class extends Controller {
  static values = { hue: String }

  connect() {
    this.element.closest(".course-home")?.style.setProperty("--hue", this.hueValue)
  }
}
