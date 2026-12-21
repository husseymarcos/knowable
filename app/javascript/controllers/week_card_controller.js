// The "This week" card rotates through its entries like a story. Hover and focus pause it;
// reduced motion keeps every entry reachable without moving on its own.
import { Controller } from "@hotwired/stimulus"

const INTERVAL = 6000

export default class extends Controller {
  static targets = ["entry", "dot"]

  connect() {
    this.index = 0
    this.reducedMotion = matchMedia("(prefers-reduced-motion: reduce)").matches
    this.resume()
  }

  disconnect() {
    this.stop()
  }

  show({ currentTarget }) {
    this.select(this.dotTargets.indexOf(currentTarget))
  }

  next() {
    this.select((this.index + 1) % this.entryTargets.length)
  }

  pause() {
    this.stop()
  }

  resume(event) {
    if (event?.relatedTarget && this.element.contains(event.relatedTarget)) return
    if (this.element.matches?.(":hover") || this.element.matches?.(":focus-within")) return
    if (this.reducedMotion || this.entryTargets.length < 2) return

    this.stop()
    this.timer = setInterval(() => this.next(), INTERVAL)
  }

  focus({ target }) {
    const entry = target.closest("[data-week-card-target='entry']")
    if (entry) this.select(this.entryTargets.indexOf(entry))
    this.pause()
  }

  select(index) {
    this.index = index
    this.entryTargets.forEach((entry, position) => entry.classList.toggle("is-active", position === index))
    this.dotTargets.forEach((dot, position) => {
      dot.classList.toggle("is-active", position === index)
      dot.classList.toggle("is-seen", position < index)
      dot.setAttribute("aria-current", String(position === index))
      if (position === index) this.restart(dot)
    })
  }

  stop() {
    clearInterval(this.timer)
    this.timer = null
  }

  restart(dot) {
    const fill = dot.firstElementChild
    if (!fill) return

    fill.style.animation = "none"
    void fill.offsetWidth
    fill.style.animation = ""
  }
}
