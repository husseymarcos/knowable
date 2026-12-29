// The focus block. It starts on a lesson, can keep the student there until it ends, and follows them elsewhere on a break.
import { Controller } from "@hotwired/stimulus"
import { focusTimer } from "ui/focus_timer"
import { lofi } from "ui/lofi"

const HOLD = 1500
const DIAL = 2 * Math.PI * 88

export default class extends Controller {
  static values = { lesson: String }

  connect() {
    if (document.documentElement.hasAttribute("data-turbo-preview")) return
    this.title = document.title
    this.off = [focusTimer.subscribe(() => this.draw()), lofi.subscribe(() => this.draw())]
    this.listen(document, "click", event => this.guardClick(event), true)
    this.listen(document, "turbo:before-visit", event => this.guardVisit(event))
    this.listen(document, "turbo:before-cache", () => this.dialog?.close())
    this.listen(document, "visibilitychange", () => this.away())
    this.listen(window, "beforeunload", event => { if (focusTimer.holding) event.preventDefault() })
    this.listen(window, "popstate", () => this.guardBack())
    this.draw()
    if (focusTimer.holding && this.here) this.trap()
  }

  disconnect() {
    this.off?.forEach(off => off())
    this.unlisten?.forEach(off => off())
    clearTimeout(this.holding); clearTimeout(this.noted)
  }

  listen(target, name, handler, capture = false) {
    target.addEventListener(name, handler, capture)
    ;(this.unlisten ||= []).push(() => target.removeEventListener(name, handler, capture))
  }

  get dialog() { return this.element.querySelector(".focus-stay") }
  get here() { return Boolean(this.lessonValue) && (!focusTimer.lesson || focusTimer.lesson.url === this.lessonValue) }
  all(selector) { return this.element.querySelectorAll(selector) }

  choose({ currentTarget }) { focusTimer.choose(currentTarget.dataset.length) }
  option({ currentTarget }) { focusTimer[currentTarget.dataset.option] = currentTarget.checked; focusTimer.changed() }
  begin({ currentTarget }) {
    this.all("[popover]:popover-open").forEach(menu => menu.hidePopover())
    focusTimer.begin({ title: currentTarget.dataset.title, url: this.lessonValue })
    if (focusTimer.holding) this.trap()
    window.scrollTo({ top: 0 })
  }
  again() { focusTimer.begin(focusTimer.lesson); if (focusTimer.holding) this.trap() }
  toggle() { focusTimer.toggle() }
  music() { lofi.toggle() }
  volume({ currentTarget }) { lofi.setVolume(Number(currentTarget.value) / 100) }

  // Turning the dial sets the length; passing twelve o'clock stops at the end instead of wrapping.
  grab(event) {
    if (focusTimer.active) return
    const dial = event.currentTarget
    event.preventDefault()
    dial.setPointerCapture(event.pointerId)
    const turn = move => {
      const box = dial.getBoundingClientRect()
      const angle = Math.atan2(move.clientX - box.left - box.width / 2, -(move.clientY - box.top - box.height / 2))
      const value = Math.round((angle < 0 ? angle + Math.PI * 2 : angle) / (Math.PI * 2) * 60), before = focusTimer.length
      focusTimer.choose(before > 45 && value < 15 ? 60 : before < 15 && value > 45 ? 1 : value || 60)
    }
    turn(event)
    const stop = () => ["pointermove", "pointerup", "pointercancel"].forEach((name, i) => dial.removeEventListener(name, i ? stop : turn))
    dial.addEventListener("pointermove", turn); dial.addEventListener("pointerup", stop); dial.addEventListener("pointercancel", stop)
  }

  nudge(event) {
    const by = { ArrowUp: 1, ArrowRight: 1, ArrowDown: -1, ArrowLeft: -1, PageUp: 5, PageDown: -5 }[event.key]
    if (!by || focusTimer.active) return
    event.preventDefault()
    focusTimer.choose(focusTimer.length + by)
  }
  stop() { focusTimer.stop() }
  end() { focusTimer.holding ? this.ask() : focusTimer.stop() }
  stay() { this.dialog.close() }

  ask() {
    if (!this.dialog.open) this.dialog.showModal()
  }

  // Ending a locked block early takes a held press, long enough to mean it.
  hold(event) {
    if (event.type === "keydown" && !["Enter", " "].includes(event.key)) return
    if (event.repeat || this.holding) return
    event.preventDefault()
    const button = event.currentTarget
    button.classList.add("is-holding")
    const cancel = () => { clearTimeout(this.holding); this.holding = null; button.classList.remove("is-holding"); ["pointerup", "pointerleave", "keyup", "blur"].forEach(name => button.removeEventListener(name, cancel)) }
    ;["pointerup", "pointerleave", "keyup", "blur"].forEach(name => button.addEventListener(name, cancel))
    this.holding = setTimeout(() => { cancel(); this.dialog.close(); focusTimer.stop() }, HOLD)
  }

  leaving(url) {
    if (!focusTimer.holding || !focusTimer.lesson) return false
    const next = new URL(url, location.href)
    return next.origin !== location.origin || next.pathname.replace(/\/$/, "") !== focusTimer.lesson.url.split("?")[0]
  }

  guardClick(event) {
    const link = event.target.closest?.("a[href]")
    if (!link || link.target === "_blank" || link.getAttribute("href").startsWith("#") || !this.leaving(link.href)) return
    event.preventDefault(); event.stopImmediatePropagation()
    this.ask()
  }

  guardVisit(event) {
    if (!this.leaving(event.detail.url)) return
    event.preventDefault()
    this.ask()
  }

  // Back goes to a copy of the lesson; the lesson then puts the copy back.
  trap() { if (!history.state?.focusTrap) history.pushState({ ...history.state, focusTrap: true }, "", location.href) }
  guardBack() {
    if (!focusTimer.holding || !this.here) return
    setTimeout(() => { this.trap(); this.ask() }, 0)
  }

  away() {
    if (document.hidden) return focusTimer.leave()
    const before = focusTimer.away
    focusTimer.back()
    if (focusTimer.away > 1 && focusTimer.away !== before) {
      const s = Math.round(focusTimer.away)
      this.note(`Paused while you were away (${Math.floor(s / 60)}:${String(s % 60).padStart(2, "0")}). Only time here counts.`)
    }
  }

  note(text) {
    this.text("note", text)
    this.element.classList.add("focus-noted")
    clearTimeout(this.noted)
    this.noted = setTimeout(() => this.element.classList.remove("focus-noted"), 5000)
  }

  draw() {
    const { mode, running, holding, active } = focusTimer, here = this.here
    this.element.dataset.focusState = active && here ? mode : ""
    this.element.classList.toggle("focus-locked", holding && here)
    this.all("[data-focus]").forEach(part => {
      part.dataset.mode = mode
      part.classList.toggle("is-running", running)
      part.classList.toggle("is-locked", holding)
    })
    this.all(".focus-bar").forEach(bar => { bar.hidden = !(active && here) })
    this.all(".focus-start").forEach(start => { start.hidden = active && here })
    this.all("[data-focus-back]").forEach(link => { link.hidden = !active || here || !focusTimer.lesson; if (focusTimer.lesson) link.href = focusTimer.lesson.url })

    this.text("clock", focusTimer.clock)
    this.text("state", mode === "break" ? "Break" : mode === "idle" ? "Focus" : !running ? "Paused" : holding ? "Focus · staying" : "Focus")
    this.text("go", `Start ${focusTimer.length} min`)
    this.all(".focus-toggle").forEach(button => button.setAttribute("aria-label", running ? "Pause" : "Resume"))
    this.text("left", `${focusTimer.minutesLeft} ${focusTimer.minutesLeft === 1 ? "minute" : "minutes"}`)
    this.all("[data-length]").forEach(button => button.setAttribute("aria-pressed", focusTimer.length === Number(button.dataset.length)))
    this.all("[data-option]").forEach(box => { box.checked = focusTimer[box.dataset.option] })
    this.all("[data-focus-music]").forEach(button => { button.setAttribute("aria-label", lofi.playing ? "Pause music" : "Play music"); button.setAttribute("aria-pressed", lofi.playing) })
    const share = Math.min(1, focusTimer.remaining / 3600)
    this.all("[data-focus-arc]").forEach(arc => { arc.style.strokeDasharray = `${share * DIAL} ${DIAL}` })
    this.all("[data-focus-knob]").forEach(knob => { knob.style.transform = `rotate(${share * 360}deg)` })
    this.all("[data-focus-dial]").forEach(dial => { dial.setAttribute("aria-valuenow", focusTimer.length); dial.setAttribute("aria-valuetext", `${focusTimer.length} minutes`); dial.setAttribute("aria-disabled", active) })
    this.all("[data-focus-volume]").forEach(input => { input.value = Math.round(lofi.volume * 100); input.style.setProperty("--p", `${lofi.volume * 100}%`) })
    this.all("[data-focus-line]").forEach(line => { line.style.transform = `scaleX(${focusTimer.progress})` })
    document.title = active ? `${focusTimer.clock} · ${mode === "break" ? "Break" : "Focus"}` : this.title
  }

  text(name, value) { this.all(`[data-focus-text="${name}"]`).forEach(node => { if (node.textContent !== value) node.textContent = value }) }
}
