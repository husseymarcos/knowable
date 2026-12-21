import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["field"]

  connect() {
    this.updateVisibility()
  }

  update(event) {
    this.updateVisibility(event.currentTarget)
  }

  updateVisibility(input = this.element.querySelector('input[name="course[remote]"]:checked')) {
    const remote = input?.value === "true"
    this.fieldTarget.setAttribute("aria-hidden", String(!remote))
    this.fieldTarget.inert = !remote
  }
}
