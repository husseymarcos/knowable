import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["trigger", "picker"]

  position() {
    if (!this.pickerTarget.matches(":popover-open")) return

    this.pickerTarget.style.maxHeight = ""
    const { top: triggerTop = 0, bottom, left } = this.triggerTarget.getBoundingClientRect()
    const viewportHeight = window.innerHeight
    const pickerHeight = this.pickerTarget.offsetHeight || 0
    const spaceBelow = viewportHeight ? viewportHeight - bottom - 24 : Infinity
    const spaceAbove = viewportHeight ? triggerTop - 24 : 0
    const placeAbove = spaceBelow < pickerHeight && spaceAbove > spaceBelow
    const available = Math.max(0, placeAbove ? spaceAbove : spaceBelow)
    const top = placeAbove ? Math.max(16, triggerTop - Math.min(pickerHeight, available) - 8) : bottom + 8

    this.pickerTarget.style.top = `${top}px`
    this.pickerTarget.style.maxHeight = Number.isFinite(available) ? `${available}px` : ""
    this.pickerTarget.style.left = `${Math.max(16, Math.min(left, window.innerWidth - this.pickerTarget.offsetWidth - 16))}px`
  }
}
