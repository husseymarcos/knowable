import assert from "node:assert/strict"
import { readFileSync } from "node:fs"

const read = path => readFileSync(new URL(`../../app/javascript/${path}`, import.meta.url), "utf8")
const cards = await import(`data:text/javascript,${encodeURIComponent(read("ui/nova_cards.js"))}`)
const marked = []
const Nova = new Function("Controller", "fitsBoth", "isSheet", "placeCards", "knownIdeas", "markTerms",
  read("controllers/nova_controller.js").replace(/^import .*\n/gm, "").replace("export default class", "return class")
)(class {}, cards.fitsBoth, cards.isSheet, cards.placeCards, (ideas, lesson, section) => section, (part, section) => marked.push([part.id, section]))

const listeners = []
const target = extra => ({
  addEventListener: (name, handler, { signal }) => {
    const entry = { name, handler }
    listeners.push(entry)
    signal.addEventListener("abort", () => listeners.splice(listeners.indexOf(entry), 1))
  }, ...extra
})
const fire = (name, event) => listeners.filter(listener => listener.name === name).forEach(listener => listener.handler(event))
const classes = () => {
  const values = new Set()
  return { values, contains: name => values.has(name), add: name => values.add(name), remove: name => values.delete(name),
    toggle(name, on = !values.has(name)) { on ? values.add(name) : values.delete(name); return on } }
}
const node = (extra = {}) => ({ hidden: true, dataset: {}, style: {}, textContent: "", value: "", attributes: {}, classList: classes(), offsetHeight: 240, offsetWidth: 330, isConnected: true,
  contains(other) { return other === this || other?.inside === this }, setAttribute(name, value) { this.attributes[name] = value },
  focus() { document.activeElement = this }, getBoundingClientRect: () => ({ left: 400, right: 1160, top: 300, bottom: 340, width: 760 }), ...extra })

let selected = null
globalThis.document = target({ activeElement: null, querySelector: () => null })
globalThis.window = target({ innerWidth: 1600, innerHeight: 900, getSelection: () => selected || { isCollapsed: true, rangeCount: 0, removeAllRanges() {} } })
globalThis.location = { hash: "" }
globalThis.matchMedia = () => ({ matches: true })

const panel = node(), recall = node(), scroller = { clientWidth: 1600, scrollTop: 0, scrollBy() {}, scrollTo() {} }
recall.dataset = { ideas: JSON.stringify([{ term: "Net force", meaning: "All pushes added up.", section: 0, source: "Forces", lesson_id: 7 }]), lessonId: "7", lessonPath: "/lessons/LESSON" }
const close = node({ inside: recall }), term = node()
recall.querySelector = () => close
let sent = 0
const nova = new Nova()
nova.element = target({ classList: classes(), style: { setProperty() {} }, querySelector: selector => ({ "#nova-panel": panel, "#main-content": scroller })[selector] || null, querySelectorAll: () => term.classList.contains("is-open") ? [term] : [] })
const launcher = node()
nova.panelTarget = node({ offsetWidth: 760 })
nova.launcherTargets = [launcher]
nova.recallTarget = recall
nova.questionTarget = node({ inside: panel, form: { requestSubmit: () => sent++ } })
nova.questionTarget.dataset.explainBack = "Explain it to Nova"
for (const name of ["selection", "section", "passage", "passageText", "about", "selectionPrompt", "recallTitle", "recallTerm", "recallMeaning", "recallSource"]) nova[`${name}Target`] = node()
nova.messagesTarget = { querySelectorAll: () => [] }
Object.assign(nova.recallTitleTarget.dataset, { remember: "Remember this?", help: "This might help" })
Object.assign(nova.recallSourceTarget.dataset, { here: "Go to SOURCE", there: "Reread SOURCE", back: "Go back" })
nova.aboutTarget.dataset.text = "About SECTION"
for (const name of ["Panel", "Recall", "Question", "Selection", "Section", "Passage", "PassageText", "SelectionPrompt"]) nova[`has${name}Target`] = true
const part = { id: "part", dataset: { section: "1" }, contains: other => other === inside, getBoundingClientRect: () => ({ top: 100 }), querySelector: () => ({ textContent: "Diagrams" }) }
const inside = { nodeType: 1, closest: () => part }
nova.documentTargets = [part]
nova.connect()

// The launcher opens the right card on the part being read, and gives focus back.
document.activeElement = launcher
nova.toggle()
assert.equal(panel.hidden, false)
assert.equal(launcher.attributes["aria-expanded"], "true")
assert.equal(nova.sectionTarget.value, "1")
assert.equal(nova.aboutTarget.textContent, "About Diagrams")
assert.equal(document.activeElement, nova.questionTarget)
fire("keydown", { key: "Escape", target: {} })
assert.equal(panel.hidden, true)
assert.equal(document.activeElement, launcher, "closing returns focus")
assert.equal(launcher.attributes["aria-expanded"], "false")

// Selecting offers help but opens nothing until the student picks it.
const range = { startContainer: inside, endContainer: inside, cloneRange() { return this }, getBoundingClientRect: () => ({ left: 500, top: 300, bottom: 320, width: 200 }) }
selected = { isCollapsed: false, rangeCount: 1, getRangeAt: () => range, toString: () => "  A passage  ", removeAllRanges() {} }
nova.selectionPromptTarget.contains = () => false
nova.capture()
assert.equal(nova.selectionPromptTarget.hidden, false)
assert.equal(panel.hidden, true)
assert.equal(nova.selectionTarget.value, "")
nova.askSelection({ currentTarget: { dataset: { prompt: "Explain this simply" } } })
assert.equal(panel.hidden, false)
assert.deepEqual([nova.selectionTarget.value, nova.sectionTarget.value, nova.passageTextTarget.textContent], ["A passage", "1", "A passage"])
assert.equal(sent, 1, "a ready-made question is sent at once")
nova.close()
assert.equal(nova.selectionTarget.value, "", "closing lets go of the passage")
range.endContainer = {}
nova.capture()
assert.equal(nova.selectionPromptTarget.hidden, true, "a selection that leaves the lesson offers nothing")
selected = null

// A term brings its meaning back on the left; Escape closes the newest card first.
term.idea = nova.ideas[0]
nova.toggle()
nova.toggleTerm(term, { focus: true })
assert.equal(recall.hidden, false)
assert.equal(panel.hidden, false, "both cards fit at this width")
assert.equal(panel.classList.contains("is-quiet"), true)
assert.equal(nova.recallTermTarget.textContent, "Net force")
assert.equal(nova.recallSourceTarget.textContent, "Go to Forces")
assert.equal(nova.recallSourceTarget.href, "#lesson-part-0")
fire("keydown", { key: "Escape", target: {} })
assert.deepEqual([recall.hidden, panel.hidden], [true, false])
assert.equal(document.activeElement, term)
fire("keydown", { key: "Escape", target: {} })
assert.equal(panel.hidden, true)

// Two misses bring the idea back once, and never over the problem on a small screen.
const problem = { id: "exercise-0", dataset: { section: "0" }, getBoundingClientRect: () => ({ top: 300, bottom: 500 }), querySelector: () => null }
scroller.clientWidth = 390
nova.stuckTargetConnected(problem)
assert.equal(recall.hidden, true)
scroller.clientWidth = 1600
nova.stuckTargetConnected(problem)
assert.equal(recall.hidden, false)
assert.equal(nova.recallTitleTarget.textContent, "This might help")
nova.closeRecall()
nova.stuckTargetConnected(problem)
assert.equal(recall.hidden, true, "the same problem interrupts once")

// Shrinking the window with both open keeps the one used last.
nova.toggle()
nova.toggleTerm(term)
assert.deepEqual([recall.hidden, panel.hidden], [false, false])
scroller.clientWidth = 390
fire("resize")
assert.deepEqual([recall.hidden, panel.hidden], [false, true])
nova.closeRecall()

// Only one card where both don't fit.
scroller.clientWidth = 1200
nova.toggle()
nova.toggleTerm(term)
assert.deepEqual([recall.hidden, panel.hidden], [false, true])
nova.closeRecall()

const enter = { key: "Enter", preventDefault() {}, target: { form: { requestSubmit: () => sent++ } } }
nova.sendOnEnter({ ...enter, isComposing: true })
nova.sendOnEnter({ ...enter, shiftKey: true })
assert.equal(sent, 1, "composition and Shift+Enter do not send")
nova.sendOnEnter(enter)
assert.equal(sent, 2)

// A part's own terms count as learned only from the problem that follows it.
nova.documentTargetConnected(part)
nova.documentTargetConnected({ id: "question", dataset: {}, closest: () => ({ dataset: { section: "1" } }) })
nova.documentTargetConnected({ id: "lesson-part-intro", dataset: {} })
assert.deepEqual(marked, [["part", 1], ["question", 2], ["lesson-part-intro", -1]])

nova.disconnect()
assert.equal(listeners.length, 0)
console.log("Nova: opening, passages, reminders, stuck help, one card at a time, keyboard and cleanup pass")
