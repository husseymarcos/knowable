import assert from "node:assert/strict"
import { readFileSync } from "node:fs"

const load = name => {
  const source = readFileSync(new URL(`../../app/javascript/controllers/${name}_controller.js`, import.meta.url), "utf8")
  return new Function("Controller", source.replace(/^import .*\n/m, "").replace("export default class", "return class"))(class {})
}
const element = (data, extra = {}) => ({ dataset: data, attributes: {}, hidden: false, focused: false, setAttribute(name, value) { this.attributes[name] = value }, focus() { this.focused = true }, ...extra })
const event = (currentTarget, extra = {}) => ({ currentTarget, button: 0, prevented: false, preventDefault() { this.prevented = true }, ...extra })

// Course tabs: a click shows one panel and keeps the section in the address; modified clicks open the link.
const urls = []
globalThis.history = { state: null, replaceState: (_state, _title, url) => urls.push(url) }
const Tabs = load("course_tabs")
const keys = ["path", "materials", "exams"]
const tabs = new Tabs()
tabs.tabTargets = keys.map(key => element({ tab: key }, { href: `/courses/1?tab=${key}` }))
tabs.panelTargets = keys.map(key => element({ tab: key }))

const click = event(tabs.tabTargets[2])
tabs.show(click)
assert.equal(click.prevented, true)
assert.deepEqual(tabs.panelTargets.map(panel => panel.hidden), [true, true, false])
assert.deepEqual(tabs.tabTargets.map(tab => tab.attributes["aria-selected"]), ["false", "false", "true"])
assert.deepEqual(tabs.tabTargets.map(tab => tab.tabIndex), [-1, -1, 0])
assert.deepEqual(urls, ["/courses/1?tab=exams"])

const newTab = event(tabs.tabTargets[0], { metaKey: true })
tabs.show(newTab)
assert.equal(newTab.prevented, false)
assert.equal(tabs.panelTargets[2].hidden, false)

// Arrow keys wrap around; Home and End jump; other keys are left alone.
tabs.move(event(tabs.tabTargets[2], { key: "ArrowRight" }))
assert.equal(tabs.panelTargets[0].hidden, false)
assert.equal(tabs.tabTargets[0].focused, true)
tabs.move(event(tabs.tabTargets[0], { key: "ArrowLeft" }))
assert.equal(tabs.panelTargets[2].hidden, false)
tabs.move(event(tabs.tabTargets[2], { key: "Home" }))
assert.equal(tabs.panelTargets[0].hidden, false)
tabs.move(event(tabs.tabTargets[0], { key: "End" }))
assert.equal(tabs.panelTargets[2].hidden, false)
const typing = event(tabs.tabTargets[2], { key: "a" })
tabs.move(typing)
assert.equal(typing.prevented, false)
