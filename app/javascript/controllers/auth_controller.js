import { Controller } from "@hotwired/stimulus"
import { calm, mood, mountNovaStars } from "ui/nova-star"

// Switches between signing in and signing up, and lets Nova react to the form:
// she reads along, ducks for passwords and peeks at a shown one.
export default class extends Controller {
  static targets = ["panel", "tab", "message", "nova"]
  static values = { signupPath: String }

  connect() {
    this.stars = mountNovaStars(this.element)
    this.worried = this.messageTargets.some(message => message.role === "alert")
    this.refuse = () => this.shake()
    this.element.addEventListener("invalid", this.refuse, true)
    this.react()
  }

  disconnect() {
    this.element.removeEventListener("invalid", this.refuse, true)
    this.stars.destroy()
  }

  switch(event) {
    if (event.metaKey || event.ctrlKey || event.shiftKey || event.altKey || event.button > 0) return
    event.preventDefault()
    if (event.currentTarget.pathname === location.pathname) return
    history.pushState({}, "", event.currentTarget.href)
    this.messageTargets.forEach(message => message.remove())
    this.worried = false
    this.restore()
    this.panelTargets.find(panel => !panel.hidden).querySelector("input:not([type=hidden])").focus({ preventScroll: true })
  }

  restore() {
    if (!this.panelTargets.length) return
    this.conceal()
    const signup = location.pathname === this.signupPathValue
    this.panelTargets.forEach(panel => {
      panel.hidden = (panel.dataset.mode === "signup") !== signup
      panel.inert = panel.hidden
    })
    this.tabTargets.forEach(tab => {
      if (tab.pathname === location.pathname) tab.setAttribute("aria-current", "page")
      else tab.removeAttribute("aria-current")
    })
    document.title = signup ? "Create your account | Knowable" : "Sign in | Knowable"
  }

  // Showing a password should not take the caret away.
  keepFocus(event) {
    event.preventDefault()
  }

  reveal({ currentTarget }) {
    this.showPassword(currentTarget, currentTarget.getAttribute("aria-pressed") !== "true")
  }

  // Going back must not bring a readable password: browsers and Turbo restore the page as it was left.
  conceal() {
    this.element.querySelectorAll(".auth-password button[aria-pressed='true']").forEach(button => this.showPassword(button, false))
  }

  showPassword(button, shown) {
    button.setAttribute("aria-pressed", String(shown))
    button.firstChild.textContent = shown ? "Hide" : "Show"
    button.closest("form").querySelectorAll('[autocomplete$="password"]').forEach(input => { input.type = shown ? "text" : "password" })
    this.react()
  }

  type() {
    this.worried = false
    this.react()
  }

  shake() {
    this.worried = true
    this.react()
    if (!calm()) this.novaTarget.firstElementChild.animate([{ rotate: "0deg" }, { rotate: "-7deg" }, { rotate: "6deg" }, { rotate: "0deg" }], { duration: 280, easing: "ease-out" })
  }

  react() {
    const star = this.novaTarget.firstElementChild
    const field = this.element.contains(document.activeElement) && document.activeElement.matches(".field input") ? document.activeElement : null
    const secret = field?.autocomplete.endsWith("password")
    const ready = this.element.querySelector(".auth-panel:not([hidden]) .auth-form:not([hidden])")?.matches(":valid")
    this.novaTarget.dataset.pose = !field ? "idle" : !secret ? "reading" : field.type === "password" ? "hiding" : "peeking"
    mood(star, this.worried ? "worried" : ready && !secret ? "happy" : undefined)

    // While she reads, the text leads her eyes instead of the pointer. Email fields
    // do not report a caret, so there she follows the end of the address.
    star.toggleAttribute("data-nova-star", !field)
    if (!field) return
    const along = Math.min(1, (field.selectionStart ?? field.value.length) / 28)
    star.style.setProperty("--look-x", `${(along - 0.5) * star.offsetWidth * 0.11}px`)
    star.style.setProperty("--look-y", `${star.offsetWidth * 0.06}px`)
  }
}
