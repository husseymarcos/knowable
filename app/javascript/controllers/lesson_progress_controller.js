import { Controller } from "@hotwired/stimulus"

// The scroll-bite layout: reading progress, bites that tick off, the lesson XP
// counter and the once-per-day "Today complete" reward.
export default class extends Controller {
  static targets = ["bar", "track", "xp", "reward", "confetti"]

  connect() {
    this.xp = 0
    this.streak = 0
    this.frame = null
    this.calm = window.matchMedia?.("(prefers-reduced-motion: reduce)").matches ?? false
    this.scroller = this.element.closest(".main") || window
    this.onScroll = () => this.schedule()
    this.onXP = event => this.addXP(event.detail)
    this.onAnswer = event => this.recordAnswer(event.detail)
    this.onFrameLoad = () => this.bindContent()
    this.scroller.addEventListener("scroll", this.onScroll, { passive: true })
    window.addEventListener("resize", this.onScroll)
    document.addEventListener("turbo:frame-load", this.onFrameLoad)
    this.element.addEventListener("lesson-widget:xp", this.onXP)
    this.element.addEventListener("lesson-widget:answer", this.onAnswer)
    this.bindContent()
    if (this.hasRewardTarget && !this.rewardTarget.dataset.shown) this.revealReward()
  }

  bindContent() {
    this.observer?.disconnect()
    this.content = this.element.querySelector(".lesson-document")
    this.bites = [...this.element.querySelectorAll(".lesson-document article > section")]
    if (typeof ResizeObserver !== "undefined" && this.content) {
      this.observer = new ResizeObserver(this.onScroll)
      this.observer.observe(this.content)
    }
    this.update()
  }

  disconnect() {
    this.scroller.removeEventListener("scroll", this.onScroll)
    window.removeEventListener("resize", this.onScroll)
    document.removeEventListener("turbo:frame-load", this.onFrameLoad)
    this.element.removeEventListener("lesson-widget:xp", this.onXP)
    this.element.removeEventListener("lesson-widget:answer", this.onAnswer)
    this.observer?.disconnect()
    if (this.frame !== null) cancelAnimationFrame(this.frame)
    this.frame = null
    this.clearConfetti()
    if (this.hasRewardTarget && this.rewardTarget.open) this.rewardTarget.close()
  }

  schedule() {
    if (this.frame !== null) return
    this.frame = requestAnimationFrame(() => {
      this.frame = null
      this.update()
    })
  }

  update() {
    if (!this.content) return
    const inApp = this.scroller !== window
    const viewportTop = inApp ? this.scroller.getBoundingClientRect().top : 0
    const viewportHeight = inApp ? this.scroller.clientHeight : window.innerHeight
    const scrollTop = inApp ? this.scroller.scrollTop : window.scrollY
    const content = this.content.getBoundingClientRect()
    const start = content.top - viewportTop + scrollTop
    const end = content.bottom - viewportTop + scrollTop - viewportHeight
    const fraction = end > start ? (scrollTop - start) / (end - start) : (content.bottom <= viewportTop + viewportHeight ? 1 : 0)
    const percent = Math.round(Math.max(0, Math.min(fraction, 1)) * 100)
    if (this.hasBarTarget) this.barTarget.style.transform = `scaleX(${percent / 100})`
    if (this.hasTrackTarget) this.trackTarget.setAttribute("aria-valuenow", percent)

    const threshold = viewportTop + viewportHeight * 0.55
    this.bites.forEach(bite => bite.classList.toggle("is-done", bite.getBoundingClientRect().bottom < threshold))
  }

  addXP({ amount, node }) {
    this.xp += amount
    if (this.hasXpTarget) return this.setXP(amount, node)
  }

  setXP(amount, node) {
    this.xpTarget.textContent = `${this.xp} XP`
    this.xpTarget.classList.remove("is-bumped")
    void this.xpTarget.offsetWidth
    this.xpTarget.classList.add("is-bumped")
    if (this.calm || !node?.getBoundingClientRect) return
    const rect = node.getBoundingClientRect()
    const float = document.createElement("span")
    float.className = "lw-xp-float"
    float.textContent = `+${amount} XP`
    float.style.left = `${rect.left + rect.width / 2}px`
    float.style.top = `${rect.top}px`
    document.body.append(float)
    setTimeout(() => float.remove(), 900)
  }

  recordAnswer({ correct }) {
    this.streak = correct ? this.streak + 1 : 0
    this.element.querySelectorAll("[data-widget='check']").forEach(widget => {
      widget.dispatchEvent(new CustomEvent("lesson-widget:streak", { detail: { streak: this.streak } }))
    })
  }

  revealReward() {
    this.rewardTarget.dataset.shown = "true"
    window.history.replaceState(null, "", `${window.location.pathname}${window.location.hash}`)
    try { this.rewardTarget.showModal() } catch { this.rewardTarget.setAttribute("open", "") }
    this.confetti()
  }

  closeReward() {
    this.rewardTarget.close()
    this.clearConfetti()
  }

  confetti() {
    if (this.calm || !this.hasConfettiTarget) return
    const colors = ["#c9f431", "#ff3d7f", "#4f8cff", "#ffb020", "#8b5cf6"]
    for (let index = 0; index < 60; index += 1) {
      const piece = document.createElement("i")
      piece.className = "lw-confetti"
      piece.style.left = `${Math.random() * 100}%`
      piece.style.background = colors[index % colors.length]
      piece.style.animationDelay = `${Math.random() * 0.6}s`
      this.confettiTarget.append(piece)
    }
  }

  clearConfetti() {
    if (this.hasConfettiTarget) this.confettiTarget.replaceChildren()
  }
}
