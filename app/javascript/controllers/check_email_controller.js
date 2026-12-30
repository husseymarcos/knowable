import { Controller } from "@hotwired/stimulus"

// "Check your email": corrects the address in place, and counts down to the next resend.
export default class extends Controller {
  static targets = ["address", "form", "actions", "edit", "resend"]
  static values = { wait: Number }

  connect() {
    this.label = this.resendTarget.textContent
    this.ready = Date.now() + this.waitValue * 1000
    this.tick()
    this.timer = setInterval(() => this.tick(), 1000)
  }

  disconnect() {
    clearInterval(this.timer)
    this.resendTarget.disabled = false
    this.resendTarget.textContent = this.label
  }

  tick() {
    const seconds = Math.ceil((this.ready - Date.now()) / 1000)
    this.resendTarget.disabled = seconds > 0
    this.resendTarget.textContent = seconds > 0 ? `Send again in ${seconds}s` : this.label
    if (seconds <= 0) clearInterval(this.timer)
  }

  edit() {
    this.show(true)
    this.formTarget.querySelector("input[type=email]").select()
  }

  cancel() {
    this.formTarget.reset()
    this.show(false)
    this.editTarget.focus()
  }

  show(editing) {
    this.formTarget.hidden = !editing
    this.addressTarget.hidden = this.actionsTarget.hidden = editing
  }
}
