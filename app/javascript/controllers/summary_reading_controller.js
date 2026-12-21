import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["bar", "content", "controls", "heading", "link", "outline", "percent", "progress", "status"]

  connect() {
    this.frame = null
    this.onScroll = () => this.scheduleUpdate()
    this.scrollContainer = this.element.closest(".main") || window
    this.scrollContainer.addEventListener("scroll", this.onScroll, { passive: true })
    window.addEventListener("resize", this.onScroll)
    if (typeof ResizeObserver !== "undefined") {
      this.observer = new ResizeObserver(this.onScroll)
      this.observer.observe(this.contentTarget)
      this.observer.observe(this.controlsTarget)
    }
    this.statusTarget.hidden = false
    this.update()
  }

  disconnect() {
    this.scrollContainer.removeEventListener("scroll", this.onScroll)
    window.removeEventListener("resize", this.onScroll)
    this.observer?.disconnect()
    if (this.frame !== null) cancelAnimationFrame(this.frame)
    this.frame = null
  }

  scheduleUpdate() {
    if (this.frame !== null) return
    this.frame = requestAnimationFrame(() => {
      this.frame = null
      this.update()
    })
  }

  navigate(event) {
    if (event.ctrlKey || event.metaKey || event.shiftKey || event.altKey || event.button > 0) return
    const heading = this.headingTargets.find(heading => `#${heading.id}` === event.currentTarget.hash)
    if (!heading) return

    if (this.hasOutlineTarget) this.outlineTarget.open = false
    heading.focus({ preventScroll: true })
    this.scheduleUpdate()
  }

  update() {
    const content = this.contentTarget.getBoundingClientRect()
    const offset = this.controlsTarget.getBoundingClientRect().height + 16
    const inApp = this.scrollContainer !== window
    const viewportTop = inApp ? this.scrollContainer.getBoundingClientRect().top : 0
    const viewportHeight = inApp ? this.scrollContainer.clientHeight : window.innerHeight
    const scrollTop = inApp ? this.scrollContainer.scrollTop : window.scrollY
    const start = content.top - viewportTop + scrollTop - offset
    const end = content.bottom - viewportTop + scrollTop - viewportHeight
    const fraction = end > start ? (scrollTop - start) / (end - start) : (content.bottom <= viewportTop + viewportHeight ? 1 : 0)
    const progress = Math.round(Math.max(0, Math.min(fraction, 1)) * 100)
    let current = this.headingTargets[0]
    const anchorMargin = current ? Number.parseFloat(getComputedStyle(current).scrollMarginTop) || 0 : 0
    const headingOffset = viewportTop + Math.max(offset, anchorMargin) + 1
    for (const heading of this.headingTargets) {
      if (heading.getBoundingClientRect().top <= headingOffset) current = heading
    }
    // Finish layout reads before writing, and leave unchanged UI alone while
    // scrolling between percentage points or section boundaries.
    const label = (this.percentTarget.dataset?.template || "%{percent}% read").replace("%{percent}", progress)
    const transform = `scaleX(${progress / 100})`
    if (this.progressTarget.value !== progress) this.progressTarget.value = progress
    if (this.percentTarget.textContent !== label) this.percentTarget.textContent = label
    if (this.barTarget.style.transform !== transform) this.barTarget.style.transform = transform
    for (const link of this.linkTargets) {
      const active = link.hash === `#${current?.id}`
      const previous = link.getAttribute("aria-current")
      if (active && previous !== "location") link.setAttribute("aria-current", "location")
      else if (!active && previous !== null) link.removeAttribute("aria-current")
    }
  }
}
