import assert from "node:assert/strict"
import { readFileSync } from "node:fs"

const source = readFileSync(new URL("../../app/javascript/controllers/sort_rows_controller.js", import.meta.url), "utf8")
const SortRows = new Function("Controller", source.replace(/^import .*\n/, "").replace("export default class", "return class"))(class {})
globalThis.window = { matchMedia: () => ({ matches: true }) }

const header = (key) => ({ dataset: { key }, sort: "none", getAttribute() { return this.sort }, setAttribute(_, value) { this.sort = value } })
const row = (course, progress) => ({ dataset: { course, progress }, getBoundingClientRect: () => ({ top: 0 }) })
const course = header("course")
const progress = header("progress")
const controller = new SortRows()
controller.headerTargets = [course, progress]
controller.bodyTarget = { children: [row("Physics", "0.5"), row("Algebra", "1.0"), row("Macro", "0.25")], append(...rows) { this.children = rows } }
const click = (target) => controller.sort({ currentTarget: { closest: () => target } })
const names = () => controller.bodyTarget.children.map((item) => item.dataset.course)

click(course)
assert.deepEqual(names(), ["Algebra", "Macro", "Physics"])
assert.equal(course.sort, "ascending")
click(course)
assert.deepEqual(names(), ["Physics", "Macro", "Algebra"])
assert.equal(course.sort, "descending")
click(progress)
assert.deepEqual(names(), ["Macro", "Physics", "Algebra"])
assert.equal(course.sort, "none")
console.log("Sort rows: text, numeric, direction, and header state pass")
