// Files dropped on the zone go through the same picker as chosen ones, so the same checks apply.
import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["input", "overlay"]

  enter(event) { if (this.carriesFiles(event)) { event.preventDefault(); this.setDragging(true) } }

  over(event) { if (this.carriesFiles(event)) { event.preventDefault(); this.setDragging(true) } }

  leave(event) { if (!this.element.contains(event.relatedTarget)) this.setDragging(false) }

  drop(event) {
    if (!this.carriesFiles(event)) return
    event.preventDefault()
    this.setDragging(false)
    if (!this.hasInputTarget) return
    this.inputTarget.files = event.dataTransfer.files
    this.inputTarget.dispatchEvent(new Event("change", { bubbles: true }))
  }

  carriesFiles(event) { return event.dataTransfer?.types.includes("Files") }

  setDragging(active) {
    this.element.classList.toggle("is-dragging", active)
    if (this.hasOverlayTarget) this.overlayTarget.hidden = !active
  }
}
