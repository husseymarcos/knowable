import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["link", "section"]

  connect() {
    this.scrollContainer = this.element.closest(".main")
    this.onScroll = () => this.syncActive()
    this.onHashChange = () => this.syncFromHash()

    this.scrollContainer?.addEventListener("scroll", this.onScroll, { passive: true })
    window.addEventListener("hashchange", this.onHashChange)
    this.syncFromHash() || this.syncActive()
  }

  disconnect() {
    this.scrollContainer?.removeEventListener("scroll", this.onScroll)
    window.removeEventListener("hashchange", this.onHashChange)
  }

  submitForm(event) {
    event.currentTarget.form?.requestSubmit()
  }

  syncFromHash() {
    const id = window.location.hash.slice(1)
    if (!id || !this.sectionTargets.some(section => section.id === id)) return false

    this.setActive(id)
    return true
  }

  syncActive() {
    const container = this.scrollContainer
    if (!container || this.sectionTargets.length === 0) return

    const atBottom = container.scrollTop + container.clientHeight >= container.scrollHeight - 2
    if (atBottom) {
      this.setActive(this.sectionTargets[this.sectionTargets.length - 1].id)
      return
    }

    const scrollMarginTop = Number.parseFloat(getComputedStyle(this.sectionTargets[0]).scrollMarginTop) || 0
    const threshold = container.getBoundingClientRect().top + scrollMarginTop + 4
    let activeId = this.sectionTargets[0].id

    for (const section of this.sectionTargets) {
      if (section.getBoundingClientRect().top <= threshold) {
        activeId = section.id
      }
    }

    this.setActive(activeId)
  }

  setActive(id) {
    this.linkTargets.forEach(link => {
      const active = link.dataset.section === id
      link.classList.toggle("is-active", active)
      if (active) {
        link.setAttribute("aria-current", "location")
      } else {
        link.removeAttribute("aria-current")
      }
    })
  }
}
