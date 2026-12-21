import assert from "node:assert/strict"
import { readFileSync } from "node:fs"
import vm from "node:vm"

const source = readFileSync(new URL("../../app/javascript/theme_state.js", import.meta.url), "utf8")
const values = new Map()
const storage = { getItem: key => values.get(key) ?? null, setItem: (key, value) => values.set(key, value) }
const root = { dataset: {} }
let prefersDark = false
const context = vm.createContext({
  window: {
    localStorage: storage,
    matchMedia: () => ({ matches: prefersDark })
  },
  document: { documentElement: root }
})
const run = () => vm.runInContext(source, context)

// Defaults to light when no preference is stored and OS is light.
run()
assert.equal(root.dataset.theme, "light")

// Respects OS dark preference when no explicit choice is saved.
prefersDark = true
run()
assert.equal(root.dataset.theme, "dark")

// Explicit stored theme wins over OS preference.
const state = context.window.KnowableTheme
state.write("light")
run()
assert.equal(root.dataset.theme, "light")
assert.equal(state.read(), "light")

// Invalid values are ignored.
values.set("knowable.theme", "sepia")
prefersDark = false
run()
assert.equal(root.dataset.theme, "light")
state.write("neon")
assert.equal(values.get("knowable.theme"), "sepia")

// Storage failure degrades gracefully.
Object.defineProperty(context.window, "localStorage", { get() { throw new Error("Storage disabled") } })
run()
assert.equal(root.dataset.theme, "light")
assert.doesNotThrow(() => context.window.KnowableTheme.write("dark"))
