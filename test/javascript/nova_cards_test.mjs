import assert from "node:assert/strict"
import { readFileSync } from "node:fs"

const load = name => import(`data:text/javascript,${encodeURIComponent(readFileSync(new URL(`../../app/javascript/ui/${name}.js`, import.meta.url), "utf8"))}`)
const { fitsBoth, isSheet, placeCards } = await load("nova_cards")
const { findTerm, knownIdeas } = await load("nova_terms")

const card = { y: 300, height: 260 }
const lesson = 760

// Neither card may cover the lesson or leave the window, at any width that shows them beside it.
for (let width = 1080; width <= 2200; width += 40) {
  for (const sides of [{ right: card }, { left: card }, { right: card, left: card }]) {
    if (sides.right && sides.left && !fitsBoth(width, lesson)) continue
    const at = placeCards({ width, height: 900, lesson, ...sides })
    const start = (width - lesson) / 2 + at.slide
    const label = `${Object.keys(sides).join("+")} at ${width}px`
    if (at.right) assert.ok(at.right.left >= start + lesson && at.right.left + at.right.width <= width, `right card clear, ${label}`)
    if (at.left) assert.ok(at.left.left >= 0 && at.left.left + at.left.width <= start, `left card clear, ${label}`)
    assert.ok(start >= 0 && start + lesson <= width, `lesson stays in view, ${label}`)
  }
}

assert.ok(placeCards({ width: 1800, height: 900, lesson, right: card }).slide === 0, "the lesson stays put when there is room")
assert.equal(isSheet(900), true)
assert.deepEqual(placeCards({ width: 390, height: 800, lesson: 366, right: card }), { sheet: true, slide: 0 })
const low = placeCards({ width: 1800, height: 900, lesson, right: { y: 880, height: 260 } })
assert.equal(low.right.top, 620, "a card asked for near the bottom stays inside the window")

assert.deepEqual(findTerm("The net  forces add up", "net force"), { index: 4, length: 11 }, "spacing, case and plurals match")
assert.equal(findTerm("a planet forced", "net force"), null, "only whole words match")
assert.equal(findTerm("f(x) grows", "f(x)")?.index, 0, "symbols in a term are literal")
assert.equal(findTerm("los vectores", "vector")?.length, 8)

const ideas = [
  { term: "Force", lesson_id: 1, section: 0 }, { term: "Torque", lesson_id: 1, section: 2 },
  { term: "force", lesson_id: 2, section: 0 }, { term: "Net force", lesson_id: 2, section: 5 }
]
assert.deepEqual(knownIdeas(ideas, 1, 1).map(idea => idea.term), ["Net force", "Force"], "earlier parts and lessons only, longest first, no repeats")
assert.deepEqual(knownIdeas(ideas, 1, 0).map(idea => [idea.term, idea.lesson_id]), [["Net force", 2], ["force", 2]])
console.log("Nova cards and terms: placement, matching and what counts as learned pass")
