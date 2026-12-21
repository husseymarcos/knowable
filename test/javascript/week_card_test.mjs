import assert from "node:assert/strict"
import { readFileSync } from "node:fs"

const source = readFileSync(new URL("../../app/javascript/controllers/week_card_controller.js", import.meta.url), "utf8")
const Controller = new Function("Controller", source.replace(/^import .*\n/m, "").replace("export default class", "return class"))(class {})
const target = (data = {}) => {
  const classes = new Set()
  return {
    dataset: data,
    attributes: {},
    style: {},
    classList: { toggle: (name, on) => on ? classes.add(name) : classes.delete(name), contains: name => classes.has(name) },
    firstElementChild: { style: {}, offsetWidth: 0 },
    setAttribute(name, value) { this.attributes[name] = value },
  }
}
const controller = new Controller()
controller.entryTargets = [target(), target(), target()]
controller.dotTargets = [target(), target(), target()]

// Picking an entry shows only it and fills its story dash, keeping the rest marked as seen.
controller.select(1)
assert.deepEqual(controller.entryTargets.map(entry => entry.classList.contains("is-active")), [false, true, false])
assert.deepEqual(controller.dotTargets.map(dot => dot.classList.contains("is-active")), [false, true, false])
assert.deepEqual(controller.dotTargets.map(dot => dot.classList.contains("is-seen")), [true, false, false])
assert.deepEqual(controller.dotTargets.map(dot => dot.attributes["aria-current"]), ["false", "true", "false"])

// Auto-advance wraps from the last entry back to the first.
controller.select(2)
controller.next()
assert.equal(controller.entryTargets[0].classList.contains("is-active"), true)

// Pausing stops the timer; hovering and focus inside the card do not resume it.
let started = 0
let stopped = 0
globalThis.setInterval = () => { started += 1; return 42 }
globalThis.clearInterval = () => { stopped += 1 }
controller.element = { contains: () => true }
controller.reducedMotion = false
controller.pause()
assert.equal(stopped, 1)
controller.resume({ relatedTarget: controller.entryTargets[0] })
assert.equal(started, 0)
controller.resume()
assert.equal(started, 1)

// Leaving the pointer while focus is still inside the card also keeps it paused.
controller.element = { contains: () => false, matches: () => true }
controller.resume()
assert.equal(started, 1)

// Reduced motion and a single entry never start the timer.
controller.element = { contains: () => false }
controller.pause()
controller.reducedMotion = true
controller.resume()
assert.equal(started, 1)
controller.reducedMotion = false
controller.entryTargets = [target()]
controller.resume()
assert.equal(started, 1)

// Focusing an entry shows it and pauses before the card continues.
controller.entryTargets = [target(), target()]
controller.dotTargets = [target(), target()]
const focused = controller.entryTargets[1]
focused.closest = () => focused
controller.focus({ target: focused })
assert.equal(focused.classList.contains("is-active"), true)
controller.disconnect()
