import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["button", "status"]
  static values = { key: String }

  async connect() {
    if (!("serviceWorker" in navigator && "PushManager" in window && "Notification" in window) || !window.isSecureContext) {
      this.buttonTarget.disabled = true
      this.statusTarget.textContent = "Browser reminders aren’t supported here. Try a supported browser or an installed web app."
    } else if (!this.keyValue) {
      this.buttonTarget.disabled = true
      this.statusTarget.textContent = "Browser reminders aren’t configured yet."
    } else {
      try {
        const registration = await navigator.serviceWorker.getRegistration("/")
        const subscription = await registration?.pushManager.getSubscription()
        const response = await fetch("/push_subscription")
        if (!response.ok) throw new Error("Could not check reminders")
        const state = await response.json()
        this.enabled = Boolean(subscription && Notification.permission === "granted" && state.enabled)
        this.updateLabel()
      } catch {
        this.statusTarget.textContent = "Couldn’t check reminders. Please try again."
      }
    }
  }

  async toggle() {
    this.buttonTarget.disabled = true
    try {
      if (this.enabled) {
        const registration = await navigator.serviceWorker.ready
        const subscription = await registration.pushManager.getSubscription()
        if (subscription) {
          await this.save(subscription, "DELETE")
          await subscription.unsubscribe()
        }
        this.enabled = false
      } else {
        const permission = await Notification.requestPermission()
        if (permission !== "granted") {
          this.statusTarget.textContent = "Allow notifications in your browser settings to receive class reminders."
          return
        }
        await navigator.serviceWorker.register("/class-reminders-worker.js")
        const registration = await navigator.serviceWorker.ready
        const key = Uint8Array.from(atob(this.keyValue.replace(/-/g, "+").replace(/_/g, "/")), (character) => character.charCodeAt(0))
        const subscription = await registration.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: key })
        await this.save(subscription, "POST")
        this.enabled = true
      }
      this.updateLabel()
    } catch {
      this.statusTarget.textContent = "Couldn’t update reminders. Please try again."
    } finally {
      this.buttonTarget.disabled = false
    }
  }

  async save(subscription, method) {
    const body = method === "POST" ? { subscription: subscription.toJSON() } : { endpoint: subscription.endpoint }
    const response = await fetch("/push_subscription", {
      method, headers: { "Content-Type": "application/json", "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]').content }, body: JSON.stringify(body)
    })
    if (!response.ok) throw new Error("Could not save reminders")
  }

  updateLabel() {
    this.buttonTarget.textContent = this.enabled ? "Turn off browser reminders" : "Enable browser reminders"
    this.statusTarget.textContent = this.enabled ? "Reminders are on for this browser, 15 minutes before class. Signing out turns them off." : "Get a reminder 15 minutes before class, even when Knowable isn’t open."
  }
}
