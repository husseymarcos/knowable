import assert from "node:assert/strict"
import { readFileSync } from "node:fs"

for (const [file, factories] of [
  ["app_shell", ["mountAppShell", "mountNavigation"]],
  ["landing", ["mountLanding", "mountNovaStars", "mountWeekSentence", "mountNovaDemos"]]
]) {
  let preview = false
  const listeners = new Map()
  globalThis.document = {
    documentElement: { hasAttribute: () => preview },
    addEventListener: (event, callback) => listeners.set(event, callback),
    removeEventListener: (event, callback) => { if (listeners.get(event) === callback) listeners.delete(event) }
  }
  const calls = []
  const mounts = factories.map(name => () => {
    calls.push(`mount:${name}`)
    return { reveal() { calls.push("reveal") }, destroy() { calls.push(`destroy:${name}`) } }
  })
  const source = readFileSync(new URL(`../../app/javascript/controllers/${file}_controller.js`, import.meta.url), "utf8")
    .replace(/^import .*\n/gm, "").replace("export default class", "return class")
  const Controller = new Function("Controller", ...factories, source)(class {}, ...mounts)
  const controller = new Controller()
  controller.element = {}
  controller.connect()
  assert.equal(calls.filter(call => call.startsWith("mount:")).length, factories.length)
  listeners.get("turbo:before-cache")()
  controller.disconnect()
  assert.equal(calls.filter(call => call.startsWith("destroy:")).length, factories.length, "cleanup runs once before caching and disconnect")
  assert.equal(listeners.size, 0)
  controller.connect()
  controller.disconnect()
  assert.equal(calls.filter(call => call.startsWith("mount:")).length, factories.length * 2, "restored pages mount again")
  preview = true
  controller.connect()
  controller.disconnect()
  assert.equal(calls.filter(call => call.startsWith("mount:")).length, factories.length * 2, "Turbo previews do not mount behavior")
}
