import assert from "node:assert/strict"
import { readFileSync } from "node:fs"

// The modules import each other through the importmap, which Node does not read.
const load = (file, names) => {
  const source = readFileSync(new URL(`../../app/javascript/ui/${file}.js`, import.meta.url), "utf8")
    .replace(/^import .*\n/gm, "").replace(/^export /gm, "")
  return new Function(`${source}\nreturn { ${names.join(", ")} }`)()
}

const { fitTopics, weekVerdict } = load("week-sentence", ["fitTopics", "weekVerdict"])
const verdict = week => weekVerdict(fitTopics(week))
assert.deepEqual(fitTopics({ minutes: 30, days: [0, 2, 4], exam: 14 }).studyDays, [0, 2, 4, 7])
assert.equal(verdict({ minutes: 30, days: [0, 2, 4], exam: 14 }), "All 8 topics fit, with 6 days to spare.")
assert.equal(verdict({ minutes: 15, days: [2], exam: 14 }), "2 of 8 topics fit. 6 do not, so I’d ask for more time.")
assert.equal(verdict({ minutes: 45, days: [0, 2, 4], exam: 7 }), "All 8 topics fit, with 2 days to spare.")

const { curve, slopeAt, slopeWords } = load("nova-demos", ["curve", "slopeAt", "slopeWords"])
for (const x of [-1.6, 0, 0.5, 2]) {
  assert.ok(Math.abs((curve(x + 1e-5) - curve(x - 1e-5)) / 2e-5 - slopeAt(x)) < 1e-4, "the slope is the curve's derivative")
}
assert.match(slopeWords(-1), /top of a hill/)
assert.match(slopeWords(1), /bottom of a valley/)
assert.match(slopeWords(0), /^Slope −3\.0\..* 3\.0 down\.$/)
assert.match(slopeWords(2), /^Slope 9\.0\..* 9\.0 up\.$/)
