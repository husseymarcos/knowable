import { Controller } from "@hotwired/stimulus"

// Brings a freshly rendered element into view once, so an upload's result is seen
// where the student is looking instead of below the fold.
export default class extends Controller {
  connect() {
    const motion = window.matchMedia("(prefers-reduced-motion: reduce)").matches ? "auto" : "smooth"
    this.element.scrollIntoView({ block: "nearest", behavior: motion })
  }
}
