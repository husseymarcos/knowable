import assert from "node:assert/strict"
import { readFileSync } from "node:fs"
const source = readFileSync(new URL("../../app/javascript/controllers/nova_controller.js", import.meta.url), "utf8")
const Nova = new Function("Controller", source.replace(/^import .*\n/, "").replace("export default class", "return class"))(class {})
const nova = new Nova()
const companion = { open: false }
let focused = false
const listeners = new Map()
nova.element = {
  querySelector: selector => selector === ".nova-companion" ? companion : selector === "#nova-panel" ? null : { focus: () => { focused = true } },
  addEventListener: (name, handler) => listeners.set(name, handler),
  removeEventListener: name => listeners.delete(name)
}
const section = { id: "lesson-section-1" }
const inside = { nodeType: 1, closest: () => section }
const outside = { nodeType: 1 }
nova.documentTarget = { contains: node => node === inside }
nova.hasDocumentTarget = nova.hasSelectionTarget = nova.hasSectionTarget = nova.hasPassageTarget = true
nova.selectionTarget = { value: "" }
nova.sectionTarget = { value: "0" }
nova.passageTarget = { hidden: true }
nova.passageTextTarget = { textContent: "" }
nova.hasSelectionPromptTarget = true
nova.selectionPromptTarget = { hidden: true, contains: () => false, offsetWidth: 130, offsetHeight: 40, style: {} }
let range = { startContainer: inside, endContainer: inside, cloneRange() { return this }, getBoundingClientRect: () => ({ left: 30, top: 100, bottom: 120, width: 200 }) }
globalThis.document = { addEventListener() {}, removeEventListener() {} }
globalThis.window = { innerWidth: 1000, innerHeight: 800, addEventListener() {}, removeEventListener() {}, getSelection: () => ({ rangeCount: 1, isCollapsed: false, removeAllRanges() {}, getRangeAt: () => range, toString: () => "  Selected explanation  " }) }
nova.connect()
listeners.get("pointerup")()
assert.equal(companion.open, false, "Selecting text must wait for an explicit Ask Nova action")
assert.equal(nova.selectionPromptTarget.hidden, false)
assert.equal(nova.selectionTarget.value, "", "Selection is not attached until the student asks")
nova.askSelection({ preventDefault() {} })
assert.equal(nova.selectionPromptTarget.hidden, true)
assert.equal(companion.open, true)
assert.equal(focused, true)
assert.equal(nova.selectionTarget.value, "Selected explanation")
assert.equal(nova.sectionTarget.value, "1")
assert.equal(nova.passageTextTarget.textContent, "Selected explanation")
assert.equal(nova.passageTarget.hidden, false)
companion.open = false
range = { startContainer: inside, endContainer: outside }
listeners.get("keyup")()
assert.equal(companion.open, false, "Cross-boundary selections must not open Nova")
assert.equal(nova.selectionPromptTarget.hidden, true)
nova.clearPassage()
assert.equal(nova.selectionTarget.value, "")
assert.equal(nova.passageTarget.hidden, true)
nova.disconnect()
assert.equal(listeners.size, 0)
console.log("Nova selection: passage context, section, opening, containment and cleanup pass")

// Both presentations use the same form and keep context and drafts when switching.
const attributes = new Map()
const panel = {
  hidden: true, dataset: { novaContext: "lesson_42" },
  setAttribute: (name, value) => attributes.set(name, value),
  removeAttribute: name => attributes.delete(name)
}
const classes = new Set()
const classList = {
  toggle(name, enabled = !classes.has(name)) {
    if (enabled) classes.add(name); else classes.delete(name)
    return enabled
  },
  add(...names) { names.forEach(name => classes.add(name)) },
  remove(...names) { names.forEach(name => classes.delete(name)) },
  contains(name) { return classes.has(name) }
}
const main = { inert: false }
const quickInput = { value: "", focus() {} }
const question = { value: "", focus() {} }
const storage = new Map()
globalThis.sessionStorage = { setItem: (key, value) => storage.set(key, value), getItem: key => storage.get(key) ?? null }
globalThis.matchMedia = () => ({ matches: false })
globalThis.location = { hash: "" }
const app = new Nova()
app.element = {
  classList,
  querySelector: selector => ({ "#nova-panel": panel, "#main-content": main, "#nova-quick-question": quickInput, "textarea[name='nova_message[request_text]']": question }[selector] || null),
  addEventListener() {}, removeEventListener() {}
}
app.questionTarget = question
app.hasQuestionTarget = true
app.modeTargets = app.launcherTargets = []
let sent = 0
const enter = { key: "Enter", preventDefault() {}, target: { form: { requestSubmit() { sent++ } } } }
app.sendOnEnter({ ...enter, isComposing: true })
app.sendOnEnter({ ...enter, shiftKey: true })
assert.equal(sent, 0, "Composition and Shift+Enter must not send")
app.sendOnEnter(enter)
assert.equal(sent, 1)
console.log("Nova keyboard: composition, Shift+Enter and sending pass")

const growing = { style: {}, scrollHeight: 220 }
app.grow({ target: growing })
assert.equal(growing.style.height, "140px", "The composer grows up to its cap")
console.log("Nova composer: growth passes")

// A complete presentation sequence verifies the effects together, not state flags.
let mobile = false
const viewportListeners = new Map()
const keyboardListeners = new Map()
globalThis.matchMedia = () => ({ matches: mobile })
window.addEventListener = (name, handler) => {
  if (!viewportListeners.has(name)) viewportListeners.set(name, new Set())
  viewportListeners.get(name).add(handler)
}
window.removeEventListener = (name, handler) => {
  const handlers = viewportListeners.get(name)
  handlers?.delete(handler)
  if (!handlers?.size) viewportListeners.delete(name)
}
app.element.addEventListener = (name, handler) => keyboardListeners.set(name, handler)
app.element.removeEventListener = name => keyboardListeners.delete(name)
const trigger = { isConnected: true, getClientRects: () => [1], focus() { document.activeElement = this } }
const firstControl = { getClientRects: () => [1], focus() { document.activeElement = this } }
const lastControl = { getClientRects: () => [1], focus() { document.activeElement = this } }
panel.querySelectorAll = () => [firstControl, lastControl]
question.focus = () => { document.activeElement = question }
const pressed = new Map()
app.expandTargets = [{ setAttribute: (name, value) => pressed.set(name, value) }]
app.connect()
app.close()
document.activeElement = trigger
quickInput.value = "Why does this work?"
app.open({ preventDefault() {} })
assert.equal(panel.hidden, false)
assert.equal(classes.has("nova-split"), true)
assert.equal(question.value, "Why does this work?", "Opening the sidebar carries the bottom composer draft")
assert.equal(document.activeElement, question)
app.expand()
assert.equal(classes.has("nova-expanded"), true)
assert.equal(pressed.get("aria-pressed"), "true")
app.expand()
assert.equal(classes.has("nova-expanded"), false)
app.toggleMode()
assert.equal(classes.has("nova-quick"), true)
assert.equal(classes.has("nova-split"), false)
assert.equal(question.value, "Why does this work?", "Switching modes keeps the conversation draft")
mobile = true
viewportListeners.get("resize").forEach(handler => handler())
assert.equal(main.inert, true)
assert.equal(attributes.get("role"), "dialog")
assert.equal(attributes.get("aria-modal"), "true")
document.activeElement = lastControl
let prevented = false
keyboardListeners.get("keydown")({ key: "Tab", preventDefault() { prevented = true } })
assert.equal(prevented, true)
assert.equal(document.activeElement, firstControl)
keyboardListeners.get("keydown")({ key: "Tab", shiftKey: true, preventDefault() {} })
assert.equal(document.activeElement, lastControl)
mobile = false
viewportListeners.get("resize").forEach(handler => handler())
assert.equal(main.inert, false)
assert.equal(attributes.has("role"), false)
assert.equal(attributes.has("aria-modal"), false)
app.close()
assert.equal(document.activeElement, trigger)
assert.equal(classes.has("nova-expanded"), false)
assert.equal(panel.hidden, true)
assert.equal(classes.has("nova-quick"), false)
app.quickReply()
app.rememberPanel()
assert.deepEqual(JSON.parse(storage.get("nova-lesson_42")), { open: true, mode: "quick" }, "Turbo caching must preserve a submitted quick reply as open")
app.disconnect()
assert.equal(main.inert, false)
app.connect()
assert.equal(panel.hidden, false)
assert.equal(classes.has("nova-quick"), true, "Reconnect restores the submitted presentation")
keyboardListeners.get("keydown")({ key: "Escape", preventDefault() {} })
assert.equal(panel.hidden, true)
assert.deepEqual(JSON.parse(storage.get("nova-lesson_42")), { open: false, mode: "quick" })
app.disconnect()
assert.equal(viewportListeners.size, 0)
assert.equal(keyboardListeners.size, 0)

// Storage failure must not prevent an explicit hash from opening Nova.
sessionStorage.getItem = sessionStorage.setItem = () => { throw new Error("Storage disabled") }
location.hash = "#nova"
app.connect()
assert.equal(panel.hidden, false)
app.close()
assert.equal(panel.hidden, true)
app.disconnect()
console.log("Nova presentation: expand, resize, modality, focus trap, focus return, reconnect and unavailable storage pass")
