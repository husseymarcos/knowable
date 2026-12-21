import assert from "node:assert/strict"
import { readFileSync } from "node:fs"

const source = readFileSync(new URL("../../app/javascript/ui/lock_in.js", import.meta.url), "utf8")
const calls = []
const held = new Set() // wake locks granted and not yet released
const pending = [] // resolvers for wake-lock requests, answered by the test
let onVisibility
const document = {
  hidden: false,
  fullscreenElement: null,
  documentElement: { requestFullscreen: async () => { calls.push("fullscreen"); document.fullscreenElement = {} } },
  exitFullscreen: async () => { calls.push("exit"); document.fullscreenElement = null },
  addEventListener: (name, handler) => { if (name === "visibilitychange") onVisibility = handler }
}
const sentinel = () => {
  const wake = { released: false, release: async () => { wake.released = true; held.delete(wake) } }
  held.add(wake)
  return wake
}
const navigator = { wakeLock: { request: () => new Promise(resolve => pending.push(() => resolve(sentinel()))) } }
const LockIn = new Function("document", "navigator", source.replace("export const lockIn = new LockIn()", "return LockIn"))(document, navigator)
const settle = async () => { while (pending.length) pending.shift()(); await new Promise(resolve => setTimeout(resolve)) }
const hide = () => { document.hidden = true; held.forEach(wake => { wake.released = true; held.delete(wake) }); onVisibility() }
const show = () => { document.hidden = false; onVisibility() }

const lock = new LockIn()
let changes = 0
lock.subscribe(() => changes++)

// Leaving the tab only counts while locked.
hide()
assert.equal(lock.away, 0)

lock.toggle()
await settle()
assert.equal(lock.locked, true)
assert.deepEqual(calls, ["fullscreen"])
assert.equal(held.size, 1, "the screen is kept awake")

// The browser drops the wake lock when the tab is hidden, so it is asked for again on return.
hide(); show(); hide()
assert.equal(lock.away, 2)
show()
await settle()
assert.equal(held.size, 1)

lock.toggle()
await settle()
assert.equal(lock.locked, false)
assert.ok(calls.includes("exit"))
assert.equal(held.size, 0, "unlocking releases the wake lock")

// Lock, unlock and lock again before the browser answers: only one wake lock is kept, and the next unlock frees it.
lock.lock(); lock.unlock(); lock.lock()
await settle()
assert.equal(held.size, 1)
lock.unlock()
await settle()
assert.equal(held.size, 0)

// Locking again starts the count over.
lock.toggle()
assert.equal(lock.away, 0)
assert.ok(changes >= 5)
