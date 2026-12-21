import { Controller } from "@hotwired/stimulus"

// The day-after Nova check-in: picks an answer, then reveals the retake branch
// or the confirmation that saves the answer.
export default class extends Controller {
  static targets = [ "outcome", "moods", "user", "reply", "retake", "confirm", "date" ]

  choose(event) {
    const button = event.currentTarget
    const outcome = button.dataset.outcome
    this.outcomeTarget.value = outcome

    this.userTarget.hidden = false
    this.userTarget.querySelector("p").textContent = button.textContent.trim()

    this.replyTarget.hidden = false
    this.replyTarget.querySelector("p").textContent = button.dataset.reply

    this.moodsTarget.hidden = true
    const rough = outcome === "rough"
    this.retakeTarget.hidden = !rough
    this.confirmTarget.hidden = rough

    if (rough) this.dateTarget?.focus()
    else this.confirmTarget.querySelector("button")?.focus()
  }
}
