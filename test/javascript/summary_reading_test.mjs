import assert from "node:assert/strict"
import { readFileSync } from "node:fs"

const source = readFileSync(new URL("../../app/javascript/controllers/summary_reading_controller.js", import.meta.url), "utf8")
const Reader = new Function("Controller", source.replace(/^import .*\n/, "").replace("export default class", "return class"))(class {})
for (const nested of [false, true]) {
  const listeners = new Map()
  const windowListeners = nested ? new Map() : listeners
  const viewportTop = nested ? 120 : 0
  const container = {
    scrollTop: 0, clientHeight: 600,
    getBoundingClientRect: () => ({ top: viewportTop }),
    addEventListener(name, listener) { listeners.set(name, listener) },
    removeEventListener(name, listener) { if (listeners.get(name) === listener) listeners.delete(name) }
  }
  let nextFrame = 0
  const frames = new Map()
  globalThis.window = {
    scrollY: 0, innerHeight: 600,
    addEventListener(name, listener) { windowListeners.set(name, listener) },
    removeEventListener(name, listener) { if (windowListeners.get(name) === listener) windowListeners.delete(name) }
  }
  const scrollTo = value => { if (nested) container.scrollTop = value; else window.scrollY = value }
  const scrollTop = () => nested ? container.scrollTop : window.scrollY
  let contentBottom = 2200
  globalThis.requestAnimationFrame = callback => { frames.set(++nextFrame, callback); return nextFrame }
  globalThis.cancelAnimationFrame = id => frames.delete(id)
  globalThis.getComputedStyle = () => ({ scrollMarginTop: "96px" })
  let observer
  let disconnected = false
  globalThis.ResizeObserver = class {
    constructor(callback) { observer = callback }
    observe() {}
    disconnect() { disconnected = true }
  }
  const flush = () => { const callbacks = [...frames.values()]; frames.clear(); callbacks.forEach(callback => callback()) }
  const attributes = () => ({ values: {}, getAttribute(key) { return this.values[key] ?? null }, setAttribute(key, value) { this.values[key] = String(value) }, removeAttribute(key) { delete this.values[key] } })
  const reader = new Reader()
  reader.element = { closest: () => nested ? container : null }
  reader.contentTarget = { getBoundingClientRect: () => ({ top: viewportTop + 200 - scrollTop(), bottom: viewportTop + contentBottom - scrollTop() }) }
  reader.controlsTarget = { getBoundingClientRect: () => ({ height: 64 }) }
  reader.statusTarget = { hidden: true }
  reader.progressTarget = {}
  reader.percentTarget = { dataset: { template: "%{percent}% read" } }
  reader.barTarget = { style: {} }
  reader.headingTargets = [200, 1000, 1800].map((top, index) => ({
    id: `section-heading-${index + 1}`, getBoundingClientRect: () => ({ top: viewportTop + top - scrollTop() }),
    focus(options) { this.focused = options }
  }))
  reader.linkTargets = reader.headingTargets.map(heading => ({ ...attributes(), hash: `#${heading.id}` }))
  reader.outlineTarget = { open: true }
  reader.hasOutlineTarget = true
  reader.connect()
  assert.equal(reader.statusTarget.hidden, false)
  assert.equal(reader.progressTarget.value, 0)
  assert.equal(reader.linkTargets[0].values["aria-current"], "location")

  // Read halfway through the notes, then to their end (before the app footer).
  scrollTo(860)
  listeners.get("scroll")()
  listeners.get("scroll")()
  assert.equal(frames.size, 1)
  flush()
  assert.equal(reader.progressTarget.value, 50)
  assert.equal(reader.percentTarget.textContent, "50% read")
  reader.percentTarget.dataset.template = "%{percent}% leído"
  reader.update()
  assert.equal(reader.percentTarget.textContent, "50% leído")
  scrollTo(1100)
  listeners.get("scroll")()
  flush()
  assert.equal(reader.linkTargets[1].values["aria-current"], "location")
  assert.equal(reader.linkTargets[0].values["aria-current"], undefined)
  scrollTo(1600)
  listeners.get("scroll")()
  flush()
  assert.equal(reader.progressTarget.value, 100)
  assert.equal(reader.barTarget.style.transform, "scaleX(1)")

  // A section link closes the outline and moves keyboard focus to the heading.
  reader.navigate({ currentTarget: reader.linkTargets[2], button: 0 })
  assert.equal(reader.outlineTarget.open, false)
  assert.deepEqual(reader.headingTargets[2].focused, { preventScroll: true })
  reader.outlineTarget.open = true
  reader.navigate({ currentTarget: reader.linkTargets[0], button: 0, ctrlKey: true })
  assert.equal(reader.outlineTarget.open, true)

  // Resize changes the fraction read; changing content height must refresh it again.
  scrollTo(860)
  reader.update()
  assert.equal(reader.progressTarget.value, 50)
  if (nested) container.clientHeight = 800
  else window.innerHeight = 800
  windowListeners.get("resize")()
  observer()
  assert.equal(frames.size, 1)
  flush()
  assert.equal(reader.progressTarget.value, 58)
  contentBottom = 3000
  observer()
  flush()
  assert.equal(reader.progressTarget.value, 36)
  reader.contentTarget = { getBoundingClientRect: () => ({ top: viewportTop + 100, bottom: viewportTop + 500 }) }
  scrollTo(0)
  reader.update()
  assert.equal(reader.progressTarget.value, 100)

  listeners.get("scroll")()
  reader.disconnect()
  assert.equal(frames.size, 0)
  assert.equal(listeners.size, 0)
  assert.equal(windowListeners.size, 0)
  assert.equal(disconnected, true)
  console.log(`Reading navigation (${nested ? "workspace" : "window"}): progress, active section, focus, resize, and cleanup pass`)
}

// A long summary should not rewrite its whole outline on every scroll frame.
// Count actual property/attribute writes, including redundant removals.
let writes = 0
const tracked = initial => new Proxy(initial, {
  set(target, key, value) { writes++; target[key] = value; return true }
})
globalThis.window = { innerHeight: 600, scrollY: 0 }
const reader = new Reader()
reader.scrollContainer = window
reader.contentTarget = { getBoundingClientRect: () => ({ top: 200 - window.scrollY, bottom: 10000 - window.scrollY }) }
reader.controlsTarget = { getBoundingClientRect: () => ({ height: 64 }) }
reader.progressTarget = tracked({ value: 0 })
reader.percentTarget = tracked({ textContent: "", dataset: {} })
reader.barTarget = { style: tracked({ transform: "" }) }
reader.headingTargets = Array.from({ length: 40 }, (_, index) => ({
  id: `heading-${index}`,
  getBoundingClientRect: () => ({ top: 200 + index * 240 - window.scrollY })
}))
reader.linkTargets = reader.headingTargets.map(heading => ({
  hash: `#${heading.id}`, values: {},
  getAttribute(key) { return this.values[key] ?? null },
  setAttribute(key, value) { writes++; this.values[key] = value },
  removeAttribute(key) { writes++; delete this.values[key] }
}))
for (let frame = 0; frame < 120; frame++) {
  window.scrollY = frame * 5
  reader.update()
}
const baselineWrites = 120 * (40 + 3)
assert.ok(writes <= baselineWrites / 2, `Expected at least 50% fewer DOM writes than ${baselineWrites}; got ${writes}`)
assert.equal(reader.progressTarget.value, 5)
assert.equal(reader.percentTarget.textContent, "5% read")
assert.equal(reader.barTarget.style.transform, "scaleX(0.05)")
assert.deepEqual(reader.linkTargets.filter(link => link.getAttribute("aria-current") === "location").map(link => link.hash), ["#heading-2"])
const before = writes
reader.update()
assert.equal(writes, before, "An unchanged frame must not mutate the DOM")
console.log(`Reading scroll: ${baselineWrites} → ${writes} DOM writes across 120 frames (${(100 * (1 - writes / baselineWrites)).toFixed(1)}% fewer)`)
