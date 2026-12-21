import assert from "node:assert/strict"
import { readFileSync } from "node:fs"

const build = file => {
  const source = readFileSync(new URL(`../../app/javascript/controllers/${file}`, import.meta.url), "utf8")
  return new Function("Controller", source.replace(/^import .*\n/, "").replace("export default class", "return class"))(class {})
}

const CalendarPicker = build("calendar_picker_controller.js")
const picker = new CalendarPicker()
const option = { dataset: { value: "7", label: "Physics", emoji: "⚛️", color: "blue" }, setAttribute() {} }
option.closest = selector => (selector === '[role="option"]' ? option : null)

const all = { dataset: { value: "", label: "All courses", emoji: "📖" }, setAttribute() {} }
all.closest = selector => (selector === '[role="option"]' ? all : null)

const attributes = []
option.setAttribute = (name, value) => attributes.push([name, value])
all.setAttribute = (name, value) => attributes.push([name, value])

let changeEvents = 0
let customEvent = null
const emojiStyle = { color: null, removeProperty(name) { if (name === "--c") this.color = null } }
const pickerStubs = {
  listTarget: { hidden: true, querySelectorAll: () => [all, option], querySelector: () => option },
  labelTarget: { textContent: "All courses" },
  emojiTarget: { textContent: "📖", style: { setProperty: (name, value) => { emojiStyle.color = value }, removeProperty: name => emojiStyle.removeProperty(name) } },
  inputTarget: { value: "", dispatchEvent: event => { changeEvents += 1; assert.equal(event.type, "change") } },
  hasInputTarget: true,
  dispatch: (name, detail) => { customEvent = [name, detail] },
  close: () => {}
}
Object.assign(picker, pickerStubs)

picker.choose({ target: option })
assert.equal(picker.labelTarget.textContent, "Physics")
assert.equal(picker.emojiTarget.textContent, "⚛️")
assert.equal(picker.inputTarget.value, "7")
assert.equal(changeEvents, 1)
assert.deepEqual(customEvent, ["change", { detail: { value: "7" } }])
assert.equal(attributes.find(([name, value]) => name === "aria-selected" && value === "true")?.[0], "aria-selected")

picker.choose({ target: all })
assert.equal(picker.labelTarget.textContent, "All courses")
assert.equal(picker.emojiTarget.textContent, "📖")
assert.equal(picker.inputTarget.value, "")
assert.equal(emojiStyle.color, null)

const Calendar = build("calendar_controller.js")
const calendar = new Calendar()
globalThis.window = { innerWidth: 1000, innerHeight: 800 }
const classes = new Set()
const dialog = {
  style: { left: "", top: "" },
  offsetWidth: 370,
  offsetHeight: 420,
  classList: {
    toggle(name, value) { if (value) classes.add(name); else classes.delete(name) },
    contains: name => classes.has(name)
  }
}
calendar.dialogTarget = dialog
calendar.trigger = { dataset: { calendarDateValue: "2026-10-20" }, getBoundingClientRect: () => ({ top: 100, bottom: 140, left: 900 }) }
calendar.position()
assert.equal(dialog.style.left, "614px")
assert.equal(dialog.style.top, "148px")
assert.ok(classes.has("is-anchored"))

window.innerWidth = 375
calendar.position()
assert.equal(dialog.style.left, "")
assert.equal(dialog.style.top, "")
assert.ok(!classes.has("is-anchored"))

const form = { dataset: { calendarUrlTemplate: "/courses/:course_id/exams" }, action: "/courses/1/exams" }
calendar.courseChanged({ target: { closest: () => form }, detail: { value: "7" } })
assert.equal(form.action, "/courses/7/exams")

calendar.dateTargets = [{ value: "2026-10-20", closest: () => ({ dataset: { calendarKind: "class" } }) }]
calendar.classDayTarget = { textContent: "" }
calendar.hasClassDayTarget = true
calendar.updateClassDay()
assert.equal(calendar.classDayTarget.textContent, "Tuesday")

calendar.dateLabelTarget = { textContent: "" }
calendar.hasDateLabelTarget = true
calendar.updateDateLabel("2026-12-18")
assert.equal(calendar.dateLabelTarget.textContent, "Friday, December 18")

console.log("Calendar: course picker selection, dialog anchoring, type switch and class day pass")
