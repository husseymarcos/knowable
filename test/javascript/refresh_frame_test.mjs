import assert from "node:assert/strict"
import { readFileSync } from "node:fs"

const source = readFileSync(new URL("../../app/javascript/controllers/refresh_frame_controller.js", import.meta.url), "utf8")
const Refresh = new Function("Controller", source.replace(/^import .*\n/, "").replace("export default class", "return class"))(class {})
const originalTimeout = globalThis.setTimeout
const originalClear = globalThis.clearTimeout
const timers = new Map()
const listeners = new Map()
const visibilityListeners = new Map()
const originalDocument = globalThis.document
globalThis.document = {
  hidden: false,
  addEventListener: (name, listener) => visibilityListeners.set(name, listener),
  removeEventListener: name => visibilityListeners.delete(name)
}
let nextId = 0
let reloads = 0
const refresh = new Refresh()
refresh.intervalValue = 3000
refresh.urlValue = "/lessons/1"
refresh.element = {
  get src() { return this.url },
  set src(value) { this.url = value; reloads++ },
  reload: () => reloads++,
  addEventListener: (name, listener) => listeners.set(name, listener),
  removeEventListener: (name, listener) => {
    assert.equal(listeners.get(name), listener)
    listeners.delete(name)
  }
}
const render = controller => listeners.get("turbo:before-frame-render")({
  target: refresh.element,
  detail: { newFrame: { dataset: { controller } } }
})
const tick = () => {
  assert.equal(timers.size, 1)
  const [id, callback] = timers.entries().next().value
  timers.delete(id)
  callback()
}

try {
  globalThis.setTimeout = (callback, delay) => {
    assert.equal(delay, 3000)
    timers.set(++nextId, callback)
    return nextId
  }
  globalThis.clearTimeout = id => timers.delete(id)
  refresh.connect()
  for (let i = 0; i < 3; i++) {
    tick()
    render("refresh-frame")
  }
  assert.equal(reloads, 3)
  assert.equal(refresh.element.src, "/lessons/1")
  globalThis.document.hidden = true
  visibilityListeners.get("visibilitychange")()
  assert.equal(timers.size, 0)
  globalThis.document.hidden = false
  visibilityListeners.get("visibilitychange")()
  assert.equal(timers.size, 1)
  listeners.get("turbo:before-frame-render")({ target: {} })
  assert.equal(timers.size, 1)
  render(undefined)
  assert.equal(timers.size, 0)
  visibilityListeners.get("visibilitychange")()
  assert.equal(timers.size, 0)
  refresh.disconnect()
  refresh.connect()
  refresh.disconnect()
  assert.equal(timers.size, 0)
  assert.equal(listeners.size, 0)
  assert.equal(visibilityListeners.size, 0)
} finally {
  globalThis.document = originalDocument
  globalThis.setTimeout = originalTimeout
  globalThis.clearTimeout = originalClear
}
console.log("Frame refresh: repeated pending responses, completion and disconnect pass")
