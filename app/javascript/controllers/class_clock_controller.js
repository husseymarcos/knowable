import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["input", "face"]

  connect() { this.update() }

  parse(value, allowHourOnly = false) {
    const text = value.trim()
    let match = text.match(/^(\d{1,2}):(\d{1,2})$/)
    if (!match && /^\d{3,4}$/.test(text)) match = [text, text.slice(0, -2), text.slice(-2)]
    if (!match && allowHourOnly && /^\d{1,2}$/.test(text)) match = [text, text, "0"]
    if (!match) return null
    const hours = Number(match[1]), minutes = Number(match[2])
    return hours < 24 && minutes < 60 ? { hours, minutes } : null
  }

  update() {
    const time = this.parse(this.inputTarget.value)
    this.inputTarget.setCustomValidity(this.inputTarget.value && !time ? "Use a 24-hour time, such as 09:30." : "")
    this.faceTarget.classList.toggle("is-unset", !this.inputTarget.value)
    if (!time) return
    this.rotate("hour", (time.hours % 12) * 30 + time.minutes / 2)
    this.rotate("minute", time.minutes * 6)
  }

  rotate(hand, angle) {
    const key = `${hand}Angle`
    const previous = this[key] ?? angle
    this[key] = previous + ((angle - previous) % 360 + 540) % 360 - 180
    this.faceTarget.style.setProperty(`--${hand}-angle`, `${this[key]}deg`)
  }

  normalize() {
    const time = this.parse(this.inputTarget.value, true)
    if (time) this.inputTarget.value = this.format(time.hours * 60 + time.minutes)
    this.update()
  }

  format(total) {
    const minutes = (total % 1440 + 1440) % 1440
    return `${String(Math.floor(minutes / 60)).padStart(2, "0")}:${String(minutes % 60).padStart(2, "0")}`
  }

  step(event) {
    this.adjust(Number(event.currentTarget.dataset.minutes))
  }

  adjustWithKeyboard(event) {
    if (event.key !== "ArrowUp" && event.key !== "ArrowDown") return
    event.preventDefault()
    this.adjust((event.key === "ArrowUp" ? 1 : -1) * (event.shiftKey ? 60 : 15))
  }

  adjust(offset) {
    const time = this.parse(this.inputTarget.value, true)
    if (!time && this.inputTarget.value) {
      this.inputTarget.reportValidity()
      return
    }
    const total = time ? time.hours * 60 + time.minutes : 9 * 60
    this.inputTarget.value = this.format(time ? total + offset : total)
    this.update()
  }
}
