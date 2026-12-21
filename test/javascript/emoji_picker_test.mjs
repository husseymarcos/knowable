import assert from "node:assert/strict"
import { readFileSync } from "node:fs"

const source = readFileSync(new URL("../../app/javascript/controllers/emoji_picker_controller.js", import.meta.url), "utf8")
const Picker = new Function("Controller", source.replace(/^import .*\n/, "").replace("export default class", "return class"))(class {})
const picker = new Picker()
globalThis.window = { innerWidth: 1000, innerHeight: 800 }
picker.triggerTarget = { getBoundingClientRect: () => ({ top: 156, bottom: 240, left: 180 }) }
picker.pickerTarget = { matches: () => true, offsetWidth: 278, offsetHeight: 220, style: {} }
picker.position()
assert.equal(picker.pickerTarget.style.top, "248px")
assert.equal(picker.pickerTarget.style.left, "180px")
assert.equal(picker.pickerTarget.style.maxHeight, "536px")

window.innerWidth = 320
picker.position()
assert.equal(picker.pickerTarget.style.left, "26px")
picker.triggerTarget.getBoundingClientRect = () => ({ top: 56, bottom: 140, left: 8 })
picker.position()
assert.equal(picker.pickerTarget.style.top, "148px")
assert.equal(picker.pickerTarget.style.left, "16px")

picker.triggerTarget.getBoundingClientRect = () => ({ top: 636, bottom: 720, left: 180 })
picker.position()
assert.equal(picker.pickerTarget.style.top, "408px")
assert.equal(picker.pickerTarget.style.maxHeight, "612px")

window.innerHeight = 320
picker.triggerTarget.getBoundingClientRect = () => ({ top: 96, bottom: 180, left: 180 })
picker.position()
assert.equal(picker.pickerTarget.style.top, "188px")
assert.equal(picker.pickerTarget.style.maxHeight, "116px")

const dynamicStyle = { maxHeight: "116px" }
picker.pickerTarget = {
  matches: () => true,
  offsetWidth: 278,
  get offsetHeight() {
    return dynamicStyle.maxHeight ? Math.min(220, parseInt(dynamicStyle.maxHeight, 10)) : 220
  },
  style: dynamicStyle
}
window.innerHeight = 400
picker.triggerTarget.getBoundingClientRect = () => ({ top: 184, bottom: 246, left: 180 })
picker.position()
assert.equal(picker.pickerTarget.style.top, "16px")
assert.equal(picker.pickerTarget.style.maxHeight, "160px")

picker.pickerTarget.matches = () => false
picker.pickerTarget.style = {}
picker.position()
assert.deepEqual(picker.pickerTarget.style, {})
console.log("Emoji picker: below trigger, viewport edges, repositioning, and closed state pass")
