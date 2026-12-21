import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["panel"]
  static values = { signupPath: String }

  switch(event) {
    if (event.metaKey || event.ctrlKey || event.shiftKey || event.altKey || event.button > 0) return
    event.preventDefault()
    this.element.classList.toggle("auth-page--instant", event.detail === 0)
    history.pushState({}, "", event.currentTarget.href)
    this.restore()
    this.panelTargets.find(panel => !panel.hidden).querySelector("input:not([type=hidden])").focus({ preventScroll: true })
  }

  restore() {
    const signup = location.pathname === this.signupPathValue
    this.element.classList.toggle("auth-page--signup", signup)
    this.panelTargets.forEach(panel => {
      panel.hidden = (panel.dataset.mode === "signup") !== signup
      panel.inert = panel.hidden
    })
    document.title = signup ? "Create your account | Knowable" : "Sign in | Knowable"
  }
}
