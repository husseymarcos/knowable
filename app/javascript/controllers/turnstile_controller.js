import { Controller } from "@hotwired/stimulus"

const SCRIPT = "https://challenges.cloudflare.com/turnstile/v0/api.js?render=explicit"
let loading

function loadTurnstile() {
  return loading ||= new Promise((resolve, reject) => {
    const script = document.createElement("script")
    const fail = () => { loading = undefined; script.remove(); reject(new Error("Turnstile did not load")) }
    const timeout = setTimeout(fail, 10_000)
    script.src = SCRIPT
    script.onload = () => { clearTimeout(timeout); resolve(window.turnstile) }
    script.onerror = () => { clearTimeout(timeout); fail() }
    document.head.append(script)
  })
}

// Runs Cloudflare's bot check once the form is on screen. A form sent before the check
// finishes waits for it, so a fast visitor does not lose what they typed.
export default class extends Controller {
  static targets = ["widget"]
  static values = { siteKey: String }

  connect() {
    this.settled = this.waiting = false
    this.widgetTarget.replaceChildren()
    this.observer = new IntersectionObserver(entries => {
      if (!entries.some(entry => entry.isIntersecting)) return
      this.observer.disconnect()
      this.start()
    })
    this.observer.observe(this.element)
  }

  disconnect() {
    this.observer.disconnect()
    if (this.widgetId) window.turnstile.remove(this.widgetId)
    this.widgetId = undefined
    this.hold(false)
  }

  async start() {
    try {
      const turnstile = await loadTurnstile()
      if (!this.element.isConnected) return
      this.widgetId = turnstile.render(this.widgetTarget, {
        sitekey: this.siteKeyValue,
        appearance: "interaction-only",
        size: this.element.clientWidth < 300 ? "compact" : "flexible", // flexible needs 300px
        theme: document.documentElement.dataset.theme === "dark" ? "dark" : "light",
        callback: () => this.settle(),
        "expired-callback": () => { this.settled = false },
        "error-callback": () => this.settle(),
        "before-interactive-callback": () => {
          this.widgetTarget.dataset.interactive = ""
          this.hold(false)
        }
      })
    } catch {
      this.settle()
    }
  }

  submit(event) {
    if (this.settled) return
    event.preventDefault()
    this.waiting = true
    if (!("interactive" in this.widgetTarget.dataset)) this.hold(true)
  }

  // Also called when the check cannot run: the server then decides and explains.
  settle() {
    this.settled = true
    this.hold(false)
    if (!this.waiting) return
    this.waiting = false
    this.element.requestSubmit()
  }

  hold(held) {
    this.element.querySelector("[type=submit]").disabled = held
  }
}
