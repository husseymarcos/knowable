import { Controller } from "@hotwired/stimulus"

// Monthly or yearly on the upgrade page. Each interval has its own price and checkout form,
// rendered by the server; this only shows the chosen one. Without JavaScript, monthly stays.
export default class extends Controller {
  static targets = ["option", "panel"]

  choose({ currentTarget }) {
    const interval = currentTarget.dataset.interval
    this.optionTargets.forEach(option => option.setAttribute("aria-pressed", String(option.dataset.interval === interval)))
    this.panelTargets.forEach(panel => { panel.hidden = panel.dataset.interval !== interval })
  }
}
