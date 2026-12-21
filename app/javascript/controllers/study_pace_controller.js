import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["minutes", "day", "summary", "timezone"]

  connect() {
    try {
      const timezone = Intl.DateTimeFormat().resolvedOptions().timeZone
      if (timezone) this.timezoneTarget.value = timezone
    } catch {
      // Keep the saved timezone when browser detection is unavailable.
    }
    this.sync()
  }

  sync() {
    const minutes = Number(this.minutesTargets.find(input => input.checked)?.value || 0)
    const days = this.dayTargets.filter(input => input.checked).length
    this.summaryTarget.textContent = days
      ? `${minutes} min × ${days} ${days === 1 ? "day" : "days"} = ${minutes * days} min / week`
      : "Choose at least one study day."
  }
}
