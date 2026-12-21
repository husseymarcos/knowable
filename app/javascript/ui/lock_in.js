// Lock in from Today: full screen, the screen kept awake, and a count of each time the student leaves the tab.
// One instance lives for as long as the tab does, so the lock holds across Turbo visits.
class LockIn {
  listeners = new Set()
  locked = false
  away = 0
  session = 0

  constructor() {
    document.addEventListener("visibilitychange", () => {
      if (!this.locked) return
      if (document.hidden) { this.away++; this.changed() } else this.keepAwake()
    })
  }

  subscribe(listener) { this.listeners.add(listener); return () => this.listeners.delete(listener) }
  changed() { this.listeners.forEach(listener => listener()) }

  toggle() { this.locked ? this.unlock() : this.lock() }

  // Called from the gesture that finished the slide, which browsers require for full screen.
  lock() {
    this.locked = true
    this.away = 0
    this.session++
    document.documentElement.requestFullscreen?.().catch(() => {})
    this.keepAwake()
    this.changed()
  }

  unlock() {
    this.locked = false
    if (document.fullscreenElement) document.exitFullscreen().catch(() => {})
    this.wake?.release().catch(() => {})
    this.wake = null
    this.changed()
  }

  // A wake lock ends whenever the tab is hidden, so it is asked for again on return.
  // A lock that arrives after its session ended, or while another is held, is released at once.
  async keepAwake() {
    const session = this.session
    try {
      const wake = await navigator.wakeLock?.request("screen")
      if (this.locked && session === this.session && (!this.wake || this.wake.released)) this.wake = wake
      else wake?.release().catch(() => {})
    } catch {}
  }
}

export const lockIn = new LockIn()
