import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["dialog", "panel", "type", "date", "dateLabel", "classDay"]

  open(event) {
    this.trigger = event.currentTarget
    const date = this.trigger.dataset.calendarDateValue || this.dateTargets[0]?.value

    this.dateTargets.forEach(input => { if (date) input.value = date })
    this.updateDateLabel(date)
    this.updateClassDay()

    this.dialogTarget.showModal()
    this.position()
    this.fieldTarget()?.focus()
  }

  close() {
    this.dialogTarget.close()
  }

  closeOnBackdrop(event) {
    if (event.target === this.dialogTarget) this.dialogTarget.close()
  }

  chooseType(event) {
    const kind = event.currentTarget.dataset.calendarKind

    this.typeTargets.forEach(button => {
      const selected = button === event.currentTarget
      button.classList.toggle("is-selected", selected)
      button.setAttribute("aria-pressed", String(selected))
    })
    this.panelTargets.forEach(panel => { panel.hidden = panel.dataset.calendarKind !== kind })
    this.fieldTarget()?.focus()
  }

  updateClassDay() {
    const input = this.dateTargets.find(field => field.closest('[data-calendar-kind="class"]'))
    if (!input?.value || !this.hasClassDayTarget) return

    this.classDayTarget.textContent = new Date(`${input.value}T12:00`).toLocaleDateString("en", { weekday: "long" })
  }

  // The exam form posts to the picked course's nested route.
  courseChanged(event) {
    const form = event.target.closest("form")
    const template = form?.dataset.calendarUrlTemplate
    if (!template) return

    form.action = template.replace(":course_id", encodeURIComponent(event.detail.value))
  }

  position() {
    const dialog = this.dialogTarget
    dialog.style.left = ""
    dialog.style.top = ""
    dialog.classList.toggle("is-anchored", window.innerWidth >= 641)
    if (!dialog.classList.contains("is-anchored") || !this.trigger) return

    const { top, bottom, left } = this.trigger.getBoundingClientRect()
    const width = dialog.offsetWidth
    const height = dialog.offsetHeight
    const spaceBelow = window.innerHeight - bottom - 16
    const anchorLeft = Math.max(16, Math.min(left, window.innerWidth - width - 16))
    const anchorTop = spaceBelow < height ? Math.max(16, top - height - 8) : bottom + 8

    dialog.style.left = `${anchorLeft}px`
    dialog.style.top = `${anchorTop}px`
  }

  updateDateLabel(date) {
    if (!date || !this.hasDateLabelTarget) return

    this.dateLabelTarget.textContent = new Date(`${date}T12:00`).toLocaleDateString("en", { weekday: "long", month: "long", day: "numeric" })
  }

  fieldTarget() {
    return this.panelTargets.find(panel => !panel.hidden)?.querySelector("input:not([type='hidden']), select, textarea")
  }
}
