import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["panel", "step", "back", "next", "submit"]

  connect() {
    this.index = 0
    this.invalid = event => {
      const index = this.panelTargets.findIndex(panel => panel.contains(event.target))
      if (index >= 0) { this.index = index; this.render() }
    }
    this.element.addEventListener("invalid", this.invalid, true)
    this.onSubmit = event => {
      if (this.index < this.panelTargets.length - 1) { event.preventDefault(); this.next() }
    }
    this.element.addEventListener("submit", this.onSubmit)
    this.render()
  }

  disconnect() {
    this.element.removeEventListener("invalid", this.invalid, true)
    this.element.removeEventListener("submit", this.onSubmit)
  }

  valid() {
    return Array.from(this.panelTargets[this.index].querySelectorAll("input,select,textarea"))
      .every(input => input.reportValidity())
  }

  next() { if (this.valid()) this.move(this.index + 1) }
  back() { this.move(this.index - 1) }
  go(event) {
    const index = Number(event.currentTarget.dataset.step)
    if (index < this.index || this.valid()) this.move(index)
  }

  move(index) {
    this.index = Math.max(0, Math.min(index, this.panelTargets.length - 1))
    this.render()
    this.panelTargets[this.index].querySelector("input:not([type=hidden]),select,textarea")?.focus()
  }

  render() {
    this.panelTargets.forEach((panel, index) => { panel.hidden = index !== this.index })
    this.stepTargets.forEach((step, index) => {
      step.classList.toggle("active", index === this.index)
      step.classList.toggle("done", index < this.index)
      if (index === this.index) step.setAttribute("aria-current", "step")
      else step.removeAttribute("aria-current")
    })
    this.backTarget.hidden = this.index === 0
    this.nextTarget.hidden = this.index === this.panelTargets.length - 1
    this.submitTarget.hidden = !this.nextTarget.hidden
  }
}
