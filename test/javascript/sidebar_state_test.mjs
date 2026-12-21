import assert from "node:assert/strict"
import { readFileSync } from "node:fs"
import vm from "node:vm"

const source = readFileSync(new URL("../../app/javascript/sidebar_state.js", import.meta.url), "utf8")
const values = new Map()
const storage = { getItem: key => values.get(key) ?? null, setItem: (key, value) => values.set(key, value) }
const classes = new Set()
const properties = new Map()
const root = { id: "app", classList: { toggle: (key, enabled) => enabled ? classes.add(key) : classes.delete(key) }, style: { setProperty: (key, value) => properties.set(key, value) } }
const context = vm.createContext({ window: { localStorage: storage }, document: { currentScript: { parentElement: root } } })
const run = () => vm.runInContext(source, context)
run()
assert.equal(classes.has("collapsed"), false)
assert.equal(properties.get("--sidebar-width"), "218px")

// An earlier width-only preference still restores the same state before paint.
values.set("knowable.sidebar.width", "90")
run()
assert.equal(classes.has("collapsed"), true)
assert.equal(properties.get("--sidebar-width"), "54px")
const state = context.window.KnowableSidebar
assert.equal(state.read().collapsed, true)

// An explicit preference wins over a previous drag width.
state.write(54, false)
run()
assert.equal(classes.has("collapsed"), false)
assert.equal(context.window.KnowableSidebar.read().width, 218)
values.delete("knowable.sidebar.collapsed")
for (const width of ["garbage", "", "0", "900"] ) {
  values.set("knowable.sidebar.width", width)
  assert.equal(state.read().collapsed, false)
}

// Both first paint and interactions continue when storage is unavailable.
Object.defineProperty(context.window, "localStorage", { get() { throw new Error("Storage disabled") } })
run()
assert.equal(classes.has("collapsed"), false)
assert.doesNotThrow(() => context.window.KnowableSidebar.write(54, true))
