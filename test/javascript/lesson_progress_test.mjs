import assert from "node:assert/strict"
import { readFileSync } from "node:fs"

const source = readFileSync(new URL("../../app/javascript/controllers/lesson_progress_controller.js", import.meta.url), "utf8")
const Progress = new Function("Controller", source.replace(/^import .*\n/, "").replace("export default class", "return class"))(class {})

const classList = () => {
  const values = new Set()
  return { add: name => values.add(name), remove: name => values.delete(name), contains: name => values.has(name), toggle(name, force) { force ? values.add(name) : values.delete(name) } }
}

const listeners = new Map()
const documentListeners = new Map()
globalThis.window = {
  scrollY: 400,
  innerHeight: 800,
  matchMedia: () => ({ matches: true }),
  addEventListener: (name, listener) => listeners.set(name, listener),
  removeEventListener: (name, listener) => { if (listeners.get(name) === listener) listeners.delete(name) }
}
globalThis.document = {
  addEventListener: (name, listener) => documentListeners.set(name, listener),
  removeEventListener: (name, listener) => { if (documentListeners.get(name) === listener) documentListeners.delete(name) }
}
globalThis.requestAnimationFrame = callback => { callback(); return 1 }
globalThis.cancelAnimationFrame = () => {}

const track = { value: null, setAttribute(name, value) { this[name] = value } }
const bar = { style: {} }
const xp = { textContent: "", classList: classList(), offsetWidth: 0 }
const bites = [900, 300].map(bottom => ({ classList: classList(), getBoundingClientRect: () => ({ bottom }) }))
const content = { getBoundingClientRect: () => ({ top: -300, bottom: 1100 }) }
const checkWidgets = [0, 1].map(() => {
  const events = []
  return { events, querySelectorAll: () => [], dispatchEvent: event => events.push(event) }
})
const element = {
  closest: () => null,
  querySelector: selector => selector === ".lesson-document" ? content : null,
  querySelectorAll: selector => selector === ".lesson-document article > section" ? bites : selector === "[data-widget='check']" ? checkWidgets : [],
  addEventListener() {},
  removeEventListener() {}
}

const progress = new Progress()
progress.element = element
progress.hasBarTarget = true
progress.barTarget = bar
progress.hasTrackTarget = true
progress.trackTarget = track
progress.hasXpTarget = true
progress.xpTarget = xp
progress.hasRewardTarget = false
progress.connect()

assert.equal(bar.style.transform, "scaleX(0.5)")
assert.equal(track["aria-valuenow"], 50)
assert.deepEqual(bites.map(bite => bite.classList.contains("is-done")), [false, true])

progress.recordAnswer({ correct: true })
assert.equal(progress.streak, 1)
progress.recordAnswer({ correct: true })
assert.equal(progress.streak, 2)
assert.equal(checkWidgets[0].events.at(-1).detail.streak, 2)
progress.recordAnswer({ correct: false })
assert.equal(checkWidgets[0].events.at(-1).detail.streak, 0)

progress.disconnect()
assert.equal(listeners.size, 0)
assert.equal(documentListeners.size, 0)
console.log("Lesson progress: scroll fraction, bites, XP, streak and cleanup pass")
