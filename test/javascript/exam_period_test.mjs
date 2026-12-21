import assert from "node:assert/strict"
import { readFileSync } from "node:fs"

const source = readFileSync(new URL("../../app/javascript/controllers/exam_period_controller.js", import.meta.url), "utf8")
const ExamPeriod = new Function("Controller", source.replace(/^import .*\n/, "").replace("export default class", "return class"))(class {})

const classList = values => {
  const names = new Set(values)
  return {
    toggle(name, on) { on ? names.add(name) : names.delete(name) },
    contains: name => names.has(name)
  }
}

const controller = new ExamPeriod()
controller.stepTemplateValue = "Step %{step} of 3"
controller.backLabelValue = "Back"
controller.cancelLabelValue = "Cancel"
controller.nextLabelValue = "Next"
controller.submitLabelValue = "Start exam period"
controller.autoOpenValue = false
controller.hasDialogTarget = true
controller.hasMenuTarget = false

const dots = [0, 1, 2].map(() => ({ classList: classList([]) }))
controller.progressTarget = { querySelectorAll: () => dots }
controller.stepLabelTarget = { textContent: "" }
controller.backTarget = { textContent: "" }
controller.nextTarget = { textContent: "" }
const panels = [1, 2, 3].map(step => ({ dataset: { step: String(step) }, hidden: false }))
controller.panelTargets = panels
const dialog = { open: false, showModal() { this.open = true }, close() { this.open = false } }
controller.dialogTarget = dialog
const starts = { value: "2026-10-05", reportValidity: () => true, focus() {} }
const ends = { value: "2026-10-21", reportValidity: () => true, setCustomValidity(message) { this.message = message } }
controller.startsTarget = starts
controller.endsTarget = ends
let submitted = false
controller.formTarget = { requestSubmit() { submitted = true } }

const row = (date, checked) => {
  const input = { value: date }
  const checkbox = { checked }
  const status = { textContent: "", dataset: { statusFrom: "From your exams", statusMissing: "Add the date", statusOff: "Paused until after the break" } }
  const element = {
    classList: classList([]),
    querySelector(selector) {
      return selector === "input[type='date']" ? input : selector === "input[type='checkbox']" ? checkbox : selector === "[data-exam-period-target='finalStatus']" ? status : null
    }
  }
  return { element, input, checkbox, status }
}
const first = row("2026-10-16", true)
const second = row("", true)
const paused = row("", false)
controller.finalRowTargets = [first.element, second.element, paused.element]

controller.connect()

first.input.value = "2026-10-25"
controller.syncEnds()
assert.equal(ends.value, "2026-10-26")

controller.advance()
controller.advance()
controller.advance()
assert.equal(submitted, true)

ends.value = "2026-10-04"
assert.equal(controller.datesValid(), false)
assert.equal(ends.message, "The end date must be after the start date.")

console.log("Exam period: steps, default end, finals switches, paused rows and date guard pass")
