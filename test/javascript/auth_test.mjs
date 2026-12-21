import assert from "node:assert/strict"
import { readFileSync } from "node:fs"

const source = readFileSync(new URL("../../app/javascript/controllers/auth_controller.js", import.meta.url), "utf8")
const Auth = new Function("Controller", source.replace(/^import .*\n/, "").replace("export default class", "return class"))(class {})
const auth = new Auth()
const classes = new Set()
let focused = false
let prevented = false
let pushed
Object.assign(globalThis, { location: { pathname: "/login" }, document: {}, history: { pushState(_state, _title, url) { pushed = url; location.pathname = new URL(url).pathname } } })
auth.signupPathValue = "/signup"
auth.element = { classList: { toggle(name, on) { on ? classes.add(name) : classes.delete(name) } } }
auth.panelTargets = ["login", "signup"].map(mode => ({ dataset: { mode }, querySelector: () => ({ focus() { focused = true } }) }))
const event = { currentTarget: { href: "http://localhost/signup" }, preventDefault() { prevented = true }, button: 0 }
auth.restore()
assert.equal(auth.panelTargets[0].hidden, false)
auth.switch(event)
assert.equal(pushed, event.currentTarget.href)
assert.ok(prevented && focused && classes.has("auth-page--signup"))
assert.equal(auth.panelTargets[0].inert, true)
assert.equal(auth.panelTargets[1].hidden, false)
assert.equal(document.title, "Create your account | Knowable")
location.pathname = "/login"
auth.restore()
assert.equal(auth.panelTargets[0].inert, false)
assert.equal(auth.panelTargets[1].hidden, true)
assert.equal(document.title, "Sign in | Knowable")
prevented = false
auth.switch({ ...event, ctrlKey: true })
assert.equal(prevented, false)
console.log("Auth switching: URL, history restore, focus, hidden forms, and modified clicks pass")
