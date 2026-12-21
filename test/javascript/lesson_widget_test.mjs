import assert from "node:assert/strict"
import { readFileSync } from "node:fs"

const source = readFileSync(new URL("../../app/javascript/controllers/lesson_widget_controller.js", import.meta.url), "utf8")
const Widget = new Function("Controller", source.replace(/^import .*\n/, "").replace("export default class", "return class"))(class {})

const classList = (...initial) => {
  const values = new Set(initial)
  return {
    add: (...names) => names.forEach(name => values.add(name)),
    remove: (...names) => names.forEach(name => values.delete(name)),
    contains: name => values.has(name),
    toggle(name, force) { force ? values.add(name) : values.delete(name) }
  }
}

const makeWidget = (type, overrides = {}) => {
  const events = []
  const element = {
    dataset: { widget: type, correctLabel: "Correct", incorrectLabel: "Not quite" },
    classList: classList(),
    dispatchEvent: event => events.push(event),
    querySelector: () => null,
    querySelectorAll: () => [],
    ...overrides
  }
  const widget = new Widget()
  widget.element = element
  widget.type = type
  widget.calm = true
  widget.timers = []
  return { widget, element, events }
}

// Key idea: each hidden word pays XP; the takeaway appears after the last one.
{
  const after = { hidden: true }
  const masks = [1, 2].map(() => ({ classList: classList(), setAttribute() {} }))
  const { widget, element, events } = makeWidget("key", {
    querySelector: selector => selector === "[data-after]" ? after : null,
    querySelectorAll: selector => selector === "[data-mask]" ? masks : []
  })
  widget.revealMask(masks[0])
  assert.equal(after.hidden, true)
  assert.equal(masks[0].classList.contains("is-revealed"), true)
  widget.revealMask(masks[1])
  assert.equal(after.hidden, false)
  assert.equal(element.classList.contains("is-won"), true)
  assert.deepEqual(events.filter(event => event.type === "lesson-widget:xp").map(event => event.detail.amount), [5, 5, 20])
}

// Shown content accepts either an element or a selector, so timers can reveal
// server-rendered prose hidden on connect.
{
  const reply = { hidden: true }
  const { widget } = makeWidget("steps", {
    querySelector: () => null,
    querySelectorAll: selector => selector === "[data-reply]" ? [ reply ] : []
  })
  widget.show("[data-reply]")
  assert.equal(reply.hidden, false)
}

// A quick check marks the right option, reveals the reasoning, and awards XP.
{
  const verdict = { textContent: "" }
  const reveal = { hidden: true, querySelector: selector => selector === "[data-verdict]" ? verdict : null }
  const options = [
    { dataset: { correct: "true" }, disabled: false, classList: classList(), style: { setProperty() {} } },
    { dataset: { correct: "false" }, disabled: false, classList: classList(), style: { setProperty() {} } }
  ]
  const { widget, element, events } = makeWidget("check", {
    querySelector: selector => selector === "[data-reveal]" ? reveal : null,
    querySelectorAll: selector => selector === "[data-option]" ? options : []
  })
  widget.answer(options[0])
  assert.equal(reveal.hidden, false)
  assert.equal(verdict.textContent, "Correct")
  assert.equal(options[0].disabled, true)
  assert.equal(options[0].classList.contains("is-correct"), true)
  assert.equal(element.classList.contains("is-won"), true)
  const answer = events.find(event => event.type === "lesson-widget:answer")
  assert.equal(answer.detail.correct, true)
  assert.equal(events.filter(event => event.type === "lesson-widget:xp").reduce((total, event) => total + event.detail.amount, 0), 30)
}

// Confidence is a native-style slider backed by a div: it stays clamped and announces its value.
{
  const slider = { setAttribute(name, value) { this[name] = value } }
  const fill = { style: {} }
  const label = { textContent: "" }
  const { widget } = makeWidget("predict", {
    querySelector: selector => ({
      "[data-confidence-slider]": slider,
      "[data-confidence-fill]": fill,
      "[data-confidence-label]": label
    })[selector] || null
  })
  widget.setConfidence(140)
  assert.equal(widget.confidence, 100)
  assert.equal(slider["aria-valuenow"], "100")
  assert.equal(fill.style.width, "100%")
  assert.equal(label.textContent, "100%")
  widget.setConfidence(-20)
  assert.equal(widget.confidence, 0)
}

console.log("Lesson widgets: key reveal, quick check, XP and confidence slider pass")
