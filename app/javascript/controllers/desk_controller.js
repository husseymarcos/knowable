// Today's Desk: picking a lesson from the day's list brings it to the front.
import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["lesson", "choice"]

  show({ currentTarget }) {
    const id = currentTarget.dataset.session
    this.lessonTargets.forEach(lesson => { lesson.hidden = lesson.dataset.session !== id })
    this.choiceTargets.forEach(choice => choice.setAttribute("aria-pressed", String(choice.dataset.session === id)))
  }
}
