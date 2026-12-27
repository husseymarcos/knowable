import assert from "node:assert/strict"
import { readFileSync } from "node:fs"

// Regression guards for the slop-audit JS bugs: a double-tap must not score a
// judge card twice, a second copy click must not strand the "Copied" label,
// a disconnected summary poll must not redirect, and stepping an empty class
// clock must apply its offset to the 09:00 default.
function loadController(file, stubs) {
  const source = readFileSync(new URL(`../../app/javascript/controllers/${file}`, import.meta.url), "utf8")
  const body = source
    .replace(/^import[\s\S]*?from\s+"[^"]+"\n/gm, "")
    .replace("export default class", "return class")
  const names = Object.keys(stubs)
  return new Function(...names, body)(...names.map(name => stubs[name]))
}

function fakeElement() {
  return {
    dataset: {},
    textContent: "",
    style: { setProperty() {} },
    classList: { add() {}, remove() {}, toggle() {}, contains: () => false },
    querySelector: () => null,
    querySelectorAll: () => [],
    dispatchEvent() {},
    setAttribute() {},
    getBoundingClientRect: () => ({ left: 0, top: 0, width: 10, height: 10 }),
    remove() {}
  }
}

const flush = () => new Promise(resolve => setImmediate(resolve))

// Judge: two votes on the same card before it leaves the deck score once.
{
  const JudgeWidget = loadController("lesson_widget_controller.js", { Controller: class {} })
  const widget = Object.create(JudgeWidget.prototype)
  widget.element = fakeElement()
  widget.judgeTotal = 1
  widget.judgeDone = 0
  widget.judgeRight = 0
  widget.calm = true
  widget.later = () => {}

  const card = fakeElement()
  card.dataset = { answer: "yes", why: "because" }
  widget.judge(card, "yes")
  widget.judge(card, "yes")
  assert.equal(widget.judgeRight, 1, "one card scores once")
  assert.equal(widget.judgeDone, 1, "one card counts once toward the deck")
}

// Copy: clicking again while "Copied" shows still restores the original label.
{
  const CopyController = loadController("copy_controller.js", { Controller: class {} })
  const controller = Object.create(CopyController.prototype)
  controller.element = fakeElement()
  controller.element.textContent = "Copy link"
  controller.textValue = "https://example.com"
  Object.defineProperty(globalThis, "navigator", { value: { clipboard: { writeText: async () => {} } }, configurable: true })
  globalThis.document = { documentElement: { lang: "en" } }

  const pending = new Map()
  let nextId = 0
  globalThis.setTimeout = fn => { const id = ++nextId; pending.set(id, fn); return id }
  globalThis.clearTimeout = id => pending.delete(id)

  controller.copy()
  await flush()
  assert.equal(controller.element.textContent, "Copied")
  controller.copy()
  await flush()
  for (const fn of pending.values()) fn()
  assert.equal(controller.element.textContent, "Copy link")
}

// Summary progress: a poll that resolves after disconnect must not visit.
{
  const visits = []
  const SummaryProgress = loadController("summary_progress_controller.js", {
    Controller: class {},
    Turbo: { visit(url) { visits.push(url) } }
  })
  const intervals = new Map()
  const timeouts = new Map()
  let nextId = 0
  globalThis.setInterval = fn => { const id = ++nextId; intervals.set(id, fn); return id }
  globalThis.setTimeout = fn => { const id = ++nextId; timeouts.set(id, fn); return id }
  globalThis.clearInterval = id => intervals.delete(id)
  globalThis.clearTimeout = id => timeouts.delete(id)

  const makeController = () => {
    const controller = Object.create(SummaryProgress.prototype)
    controller.element = fakeElement()
    controller.barTarget = { style: {} }
    controller.trackTarget = { setAttribute() {} }
    controller.remainingTarget = { dataset: { seconds: "%{count}s", minutes: "%{count}m", finished: "done" }, textContent: "" }
    controller.startedAtValue = new Date().toISOString()
    controller.durationValue = 60000
    controller.statusUrlValue = "/status"
    controller.hasStatusUrlValue = true
    return controller
  }

  let resolveFetch
  globalThis.fetch = () => new Promise(resolve => { resolveFetch = resolve })
  const done = { ok: true, json: async () => ({ done: true, url: "/done" }) }

  const disconnected = makeController()
  disconnected.connect()
  for (const fn of [...timeouts.values()]) fn()
  disconnected.disconnect()
  resolveFetch(done)
  await flush()
  assert.deepEqual(visits, [], "no visit after disconnect")

  const connected = makeController()
  connected.connect()
  for (const fn of [...timeouts.values()]) fn()
  resolveFetch(done)
  await flush()
  assert.deepEqual(visits, ["/done"], "a connected poll still visits when done")
  connected.disconnect()
}

// Class clock: stepping an empty input applies the offset to the 09:00 default.
{
  const ClassClock = loadController("class_clock_controller.js", { Controller: class {} })
  const clock = Object.create(ClassClock.prototype)
  clock.inputTarget = { value: "", setCustomValidity() {}, reportValidity() {} }
  clock.faceTarget = { classList: { toggle() {} }, style: { setProperty() {} } }

  clock.adjust(-15)
  assert.equal(clock.inputTarget.value, "08:45")
  clock.inputTarget.value = ""
  clock.adjust(15)
  assert.equal(clock.inputTarget.value, "09:15")
  clock.inputTarget.value = "23:45"
  clock.adjust(30)
  assert.equal(clock.inputTarget.value, "00:15")
}
