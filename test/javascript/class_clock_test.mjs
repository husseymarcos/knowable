import assert from "node:assert/strict"
import { readFileSync } from "node:fs"

const source = readFileSync(new URL("../../app/javascript/controllers/class_clock_controller.js", import.meta.url), "utf8")
const Clock = new Function("Controller", source.replace(/^import .*\n/, "").replace("export default class", "return class"))(class {})
const clock = new Clock()
const angles = {}
let unset
clock.faceTarget = { style: { setProperty: (key, value) => angles[key] = value }, classList: { toggle: (_, value) => unset = value } }
let customValidity
clock.inputTarget = { value: "14:30", setCustomValidity: value => customValidity = value }
clock.connect()
assert.equal(angles["--hour-angle"], "75deg")
assert.equal(angles["--minute-angle"], "180deg")
assert.equal(unset, false)
assert.equal(customValidity, "")
clock.inputTarget.value = "25:00"
clock.update()
assert.equal(customValidity, "Use a 24-hour time, such as 09:30.")
clock.inputTarget.value = "00:00"
clock.update()
assert.equal(angles["--hour-angle"], "0deg")
assert.equal(unset, false)
assert.equal(customValidity, "")
clock.inputTarget.value = ""
clock.update()
assert.equal(unset, true)
assert.equal(angles["--minute-angle"], "0deg")
console.log("Class clock: initial value, midnight and cleared time pass")
