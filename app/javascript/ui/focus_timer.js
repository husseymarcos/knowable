// One focus block for the tab, started from a lesson. Time comes from the clock, so a sleeping tab stays correct.
import { lofi } from "ui/lofi"

// A break is a fifth of the block, at least two minutes.
const rest = minutes => Math.max(2, Math.round(minutes / 5))

class FocusTimer {
  listeners = new Set()
  length = 25
  mode = "idle" // idle, focus, break
  running = false
  locked = true
  withMusic = true
  lesson = null // { title, url }
  left = 25 * 60
  away = 0

  subscribe(listener) { this.listeners.add(listener); return () => this.listeners.delete(listener) }
  changed() { this.listeners.forEach(listener => listener()) }
  get total() { return (this.mode === "break" ? rest(this.length) : this.length) * 60 }
  get remaining() { return this.running ? Math.max(0, (this.endsAt - Date.now()) / 1000) : this.left }
  get progress() { return this.mode === "idle" ? 0 : 1 - this.remaining / this.total }
  get active() { return this.mode !== "idle" }
  // Locked only while a focus block is under way.
  get holding() { return this.locked && this.mode === "focus" }
  get clock() { const s = Math.ceil(this.remaining - 0.001); return `${String(Math.floor(s / 60)).padStart(2, "0")}:${String(s % 60).padStart(2, "0")}` }
  get minutesLeft() { return Math.max(1, Math.ceil(this.remaining / 60)) }

  choose(length) {
    if (this.active) return
    this.length = Math.min(60, Math.max(1, Math.round(Number(length))))
    this.left = this.total
    this.changed()
  }

  begin(lesson) {
    this.lesson = lesson
    this.mode = "focus"
    this.left = this.total
    this.away = 0
    this.start()
    if (this.withMusic) lofi.play()
  }

  start() {
    lofi.open()
    this.endsAt = Date.now() + this.left * 1000
    this.running = true
    clearInterval(this.timer)
    this.timer = setInterval(() => this.tick(), 200)
    this.changed()
  }

  pause() { if (!this.running) return; this.left = this.remaining; this.running = false; clearInterval(this.timer); this.changed() }
  toggle() { this.running ? this.pause() : this.start() }
  tick() { this.remaining <= 0 ? this.finish() : this.changed() }

  // A locked block only counts time spent on the lesson.
  leave() { if (this.holding && this.running) { this.pause(); this.leftAt = Date.now() } }
  back() {
    if (!this.leftAt) return
    this.away = (Date.now() - this.leftAt) / 1000
    this.leftAt = null
    this.start()
  }

  finish() {
    if (this.mode === "focus") {
      this.mode = "break"
      this.left = this.total
      lofi.pause()
      lofi.chime("break")
      this.start()
    } else {
      lofi.chime("focus")
      this.stop()
    }
  }

  stop() {
    this.running = false
    clearInterval(this.timer)
    this.mode = "idle"
    this.left = this.length * 60
    this.away = 0
    lofi.pause()
    this.changed()
  }
}
export const focusTimer = new FocusTimer()
