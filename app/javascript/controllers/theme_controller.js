import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["option"]

  connect() {
    this.sync = () => this.render()
    window.addEventListener("knowable:theme-change", this.sync)
    this.render()
  }

  disconnect() {
    window.removeEventListener("knowable:theme-change", this.sync)
  }

  select(event) {
    const theme = event.currentTarget.dataset.themeValue
    if (!theme || !window.KnowableTheme) return

    window.KnowableTheme.write(theme)
    window.KnowableTheme.apply(theme)
    window.dispatchEvent(new CustomEvent("knowable:theme-change", { detail: { theme } }))
  }

  render() {
    const current = document.documentElement.dataset.theme || window.KnowableTheme?.read() || "light"
    this.optionTargets.forEach(button => {
      const active = button.dataset.themeValue === current
      button.classList.toggle("is-active", active)
      button.setAttribute("aria-pressed", String(active))
    })
  }
}
