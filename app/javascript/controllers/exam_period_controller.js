import { Controller } from "@hotwired/stimulus"

// The 3-step exam-period setup, its band/header menu, and the finals switches.
export default class extends Controller {
  static targets = [ "dialog", "menu", "form", "panel", "progress", "stepLabel", "back", "next", "starts", "ends", "finalRow" ]
  static values = {
    autoOpen: Boolean,
    stepTemplate: String,
    backLabel: String,
    cancelLabel: String,
    nextLabel: String,
    submitLabel: String
  }

  connect() {
    this.step = 1
    this.endsTouched = false
    if (!this.hasDialogTarget) return

    this.refreshFinals()
    this.showStep(1)
    if (this.autoOpenValue) this.openSetup()
  }

  openSetup(event) {
    event?.preventDefault()
    if (!this.hasDialogTarget) return

    this.showStep(1)
    this.closeMenu()
    if (!this.dialogTarget.open) this.dialogTarget.showModal()
    this.startsTarget?.focus()
  }

  closeSetup() {
    this.dialogTarget.close()
  }

  closeSetupOnBackdrop(event) {
    if (event.target === this.dialogTarget) this.closeSetup()
  }

  advance() {
    if (this.step < 3) {
      if (this.step === 1 && !this.datesValid()) return

      this.showStep(this.step + 1)
      return
    }

    if (!this.datesValid()) {
      this.showStep(1)
      return
    }
    this.formTarget.requestSubmit()
  }

  back() {
    if (this.step === 1) {
      this.closeSetup()
      return
    }
    this.showStep(this.step - 1)
  }

  showStep(step) {
    this.step = step
    this.panelTargets.forEach(panel => { panel.hidden = Number(panel.dataset.step) !== step })
    this.progressTarget.querySelectorAll("i").forEach((dot, index) => dot.classList.toggle("is-on", index < step))
    this.stepLabelTarget.textContent = this.stepTemplateValue.replace("%{step}", step)
    this.backTarget.textContent = step === 1 ? this.cancelLabelValue : this.backLabelValue
    this.nextTarget.textContent = step === 3 ? this.submitLabelValue : this.nextLabelValue
  }

  datesChanged() {
    this.syncEnds()
  }

  markEndsTouched() {
    this.endsTouched = true
  }

  // The default end is the day after the latest final, until the student edits it.
  syncEnds() {
    if (this.endsTouched) return

    const dates = this.finalRowTargets
      .filter(row => this.checked(row))
      .map(row => this.dateInput(row)?.value)
      .filter(Boolean)
      .map(value => new Date(`${value}T12:00`))
    if (!dates.length) return

    const latest = new Date(Math.max(...dates))
    latest.setDate(latest.getDate() + 1)
    this.endsTarget.value = this.formatDate(latest)
  }

  toggleFinal(event) {
    const row = event.target.closest("[data-exam-period-target='finalRow']")
    this.refreshRow(row)
    this.syncEnds()
  }

  finalDateChanged(event) {
    this.refreshRow(event.target.closest("[data-exam-period-target='finalRow']"))
    this.syncEnds()
  }

  openMenu(event) {
    event?.preventDefault()
    if (!this.hasMenuTarget) return

    if (!this.menuTarget.open) this.menuTarget.showModal()
  }

  closeMenu() {
    if (this.hasMenuTarget && this.menuTarget.open) this.menuTarget.close()
  }

  closeMenuOnBackdrop(event) {
    if (event.target === this.menuTarget) this.closeMenu()
  }

  edit() {
    this.closeMenu()
    this.openSetup()
  }

  datesValid() {
    const starts = this.startsTarget?.value
    const ends = this.endsTarget?.value
    if (!this.endsTarget) return true

    this.endsTarget.setCustomValidity("")
    if (!starts || !ends) {
      this.endsTarget.setCustomValidity("Add the start and end dates.")
      this.endsTarget.reportValidity()
      return false
    }
    if (ends <= starts) {
      this.endsTarget.setCustomValidity("The end date must be after the start date.")
      this.endsTarget.reportValidity()
      return false
    }
    return true
  }

  refreshFinals() {
    this.finalRowTargets.forEach(row => this.refreshRow(row))
  }

  refreshRow(row) {
    if (!row) return

    const input = this.dateInput(row)
    const checked = this.checked(row)
    row.classList.toggle("is-paused", !checked)
    row.classList.toggle("is-missing", checked && !input?.value)

    const status = row.querySelector("[data-exam-period-target='finalStatus']")
    if (!status) return

    status.textContent = !checked
      ? status.dataset.statusOff
      : (input?.value ? status.dataset.statusFrom : status.dataset.statusMissing)
  }

  dateInput(row) {
    return row.querySelector("input[type='date']")
  }

  checked(row) {
    return row.querySelector("input[type='checkbox']").checked
  }

  formatDate(date) {
    const year = date.getFullYear()
    const month = String(date.getMonth() + 1).padStart(2, "0")
    const day = String(date.getDate()).padStart(2, "0")
    return `${year}-${month}-${day}`
  }
}
