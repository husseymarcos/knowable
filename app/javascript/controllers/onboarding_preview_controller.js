import { Controller } from "@hotwired/stimulus"

// Mirrors the course name into the setup sidebar's course tile while the student types.
export default class extends Controller {
  static targets = ["name"]

  update(event) {
    if (event.target.name !== "course[name]" || !this.hasNameTarget) return
    this.nameTarget.textContent = event.target.value.trim() || this.nameTarget.dataset.placeholder
  }
}
