import assert from "node:assert/strict"
import { readFileSync } from "node:fs"

const source = readFileSync(new URL("../../app/javascript/ui/focus_timer.js", import.meta.url), "utf8")
const calls = []
const lofi = { open() {}, play() { calls.push("play") }, pause() { calls.push("pause") }, chime(kind) { calls.push(`chime:${kind}`) } }
const FocusTimer = new Function("lofi", source.replace(/^import .*\n/m, "").replace("export const focusTimer = new FocusTimer()", "return FocusTimer"))(lofi)

let now = 0
Date.now = () => now
globalThis.setInterval = () => 1
globalThis.clearInterval = () => {}

const timer = new FocusTimer()
timer.choose(90)
assert.equal(timer.length, 60, "one turn of the dial is an hour")
timer.choose(0)
assert.equal(timer.length, 1)
timer.choose(25)
assert.equal(timer.clock, "25:00")

timer.begin({ title: "Forces", url: "/lessons/1" })
assert.deepEqual([timer.mode, timer.running, timer.holding], ["focus", true, true])
assert.deepEqual(calls, ["play"])
timer.choose(50)
assert.equal(timer.length, 25, "the length is fixed once a block starts")

now = 10 * 60 * 1000
assert.equal(timer.clock, "15:00")
assert.equal(timer.minutesLeft, 15)

// Leaving a locked block pauses it; time away is not counted.
timer.leave()
now += 5 * 60 * 1000
assert.equal(timer.clock, "15:00")
timer.back()
assert.equal(timer.away, 300)
assert.equal(timer.running, true)

// The block ends in a break of a fifth of its length, then returns to idle.
now += 15 * 60 * 1000
timer.tick()
assert.equal(timer.mode, "break")
assert.equal(timer.holding, false)
assert.equal(timer.clock, "05:00")
assert.deepEqual(calls.slice(-2), ["pause", "chime:break"])
now += 5 * 60 * 1000
timer.tick()
assert.equal(timer.mode, "idle")
assert.equal(calls.includes("chime:focus"), true)
assert.equal(timer.clock, "25:00")

// Short blocks still get a two-minute break, and an unlocked block keeps counting away from the lesson.
const short = new FocusTimer()
short.locked = false
short.withMusic = false
short.choose(5)
short.begin({ title: "Forces", url: "/lessons/1" })
short.leave()
now += 60 * 1000
assert.equal(short.clock, "04:00")
now += 4 * 60 * 1000
short.tick()
assert.equal(short.clock, "02:00")
