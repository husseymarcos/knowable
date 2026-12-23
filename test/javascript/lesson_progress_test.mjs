import assert from "node:assert/strict"
import { readFileSync } from "node:fs"

const source = readFileSync(new URL("../../app/javascript/controllers/lesson_progress_controller.js", import.meta.url), "utf8")
const Progress = new Function("Controller", source.replace(/^import .*\n/, "").replace("export default class", "return class"))(class {})

const listeners = new Map()
const checks = [0, 1].map(() => {
  const events = []
  return { events, dispatchEvent: event => events.push(event) }
})
globalThis.window = { matchMedia: () => ({ matches: true }) }

const progress = new Progress()
progress.element = {
  querySelectorAll: selector => selector === "[data-widget='check']" ? checks : [],
  addEventListener: (name, listener) => listeners.set(name, listener),
  removeEventListener: (name, listener) => { if (listeners.get(name) === listener) listeners.delete(name) }
}
progress.hasRewardTarget = false
progress.connect()

const answer = correct => listeners.get("lesson-widget:answer")({ detail: { correct } })
answer(true)
answer(true)
assert.deepEqual(checks.map(check => check.events.at(-1).detail.streak), [2, 2], "every check hears the streak")
answer(false)
assert.equal(checks[0].events.at(-1).detail.streak, 0)

progress.disconnect()
assert.equal(listeners.size, 0)
console.log("Lesson progress: streak and cleanup pass")
