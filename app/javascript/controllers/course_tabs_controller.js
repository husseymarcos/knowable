// Course sections. Each tab is also a link, so the open section survives reloads and works without JavaScript.
import { Controller } from "@hotwired/stimulus"

const STEPS = { ArrowRight: 1, ArrowLeft: -1 }

export default class extends Controller {
  static targets = ["tab", "panel"]

  show(event) {
    if (event.metaKey || event.ctrlKey || event.shiftKey || event.button > 0) return
    event.preventDefault()
    this.select(event.currentTarget)
  }

  // Arrow keys, Home and End move between tabs, as in any tab list.
  move(event) {
    const tabs = this.tabTargets, index = tabs.indexOf(event.currentTarget)
    const next = event.key === "Home" ? 0 : event.key === "End" ? tabs.length - 1 : STEPS[event.key] && (index + STEPS[event.key] + tabs.length) % tabs.length
    if (next === undefined) return
    event.preventDefault()
    this.select(tabs[next])
    tabs[next].focus()
  }

  select(tab) {
    const key = tab.dataset.tab
    this.tabTargets.forEach(item => {
      item.setAttribute("aria-selected", String(item === tab))
      item.tabIndex = item === tab ? 0 : -1
    })
    this.panelTargets.forEach(panel => { panel.hidden = panel.dataset.tab !== key })
    history.replaceState(history.state, "", tab.href)
  }
}
