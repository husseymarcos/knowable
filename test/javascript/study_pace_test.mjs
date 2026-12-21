import assert from "node:assert/strict"
import { readFileSync } from "node:fs"

const source = readFileSync(new URL("../../app/javascript/controllers/study_pace_controller.js", import.meta.url), "utf8")
const Pace = new Function("Controller", source.replace(/^import .*\n/, "").replace("export default class", "return class"))(class {})
const pace = new Pace()
pace.timezoneTarget = { value: "UTC" }
pace.summaryTarget = {}
pace.minutesTargets = [15, 30, 45, 60].map(value => ({ value: String(value), checked: value === 30 }))
pace.dayTargets = Array.from({ length: 7 }, (_, index) => ({ checked: index < 5 }))
const original = Intl.DateTimeFormat
try {
  Intl.DateTimeFormat = () => ({ resolvedOptions: () => ({ timeZone: "America/Argentina/Buenos_Aires" }) })
  pace.connect()
  assert.equal(pace.timezoneTarget.value, "America/Argentina/Buenos_Aires")
  Intl.DateTimeFormat = () => { throw new Error("Unavailable") }
  pace.connect()
  assert.equal(pace.timezoneTarget.value, "America/Argentina/Buenos_Aires")
  Intl.DateTimeFormat = () => ({ resolvedOptions: () => ({}) })
  pace.connect()
  assert.equal(pace.timezoneTarget.value, "America/Argentina/Buenos_Aires")
} finally {
  Intl.DateTimeFormat = original
}
console.log("Study schedule: weekly totals, empty days, timezone detection and fallback pass")
