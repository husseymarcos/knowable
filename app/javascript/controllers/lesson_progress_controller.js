import { Controller } from "@hotwired/stimulus"

// Tells the lesson's checks about the current streak, and shows the once-per-day "Today complete" reward.
export default class extends Controller {
  static targets = ["reward", "confetti"]

  connect() {
    this.streak = 0
    this.calm = window.matchMedia?.("(prefers-reduced-motion: reduce)").matches ?? false
    this.onAnswer = event => this.recordAnswer(event.detail)
    this.element.addEventListener("lesson-widget:answer", this.onAnswer)
    if (this.hasRewardTarget && !this.rewardTarget.dataset.shown) this.revealReward()
  }

  disconnect() {
    this.element.removeEventListener("lesson-widget:answer", this.onAnswer)
    this.clearConfetti()
    if (this.hasRewardTarget && this.rewardTarget.open) this.rewardTarget.close()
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
