import assert from "node:assert/strict"
import { readFileSync } from "node:fs"

function loadController(file, stubs) {
  const source = readFileSync(new URL(`../../app/javascript/controllers/${file}`, import.meta.url), "utf8")
  const body = source
    .replace(/^import[\s\S]*?from\s+"[^"]+"\n/gm, "")
    .replace("export default class", "return class")
  const names = Object.keys(stubs)
  return new Function(...names, body)(...names.map(name => stubs[name]))
}

// Starting a focus block from the lesson actions menu closes the popovers
// behind it instead of leaving the menu covering the lesson.
{
  const begun = []
  const FocusBlock = loadController("focus_block_controller.js", {
    Controller: class {},
    focusTimer: { begin: (args) => begun.push(args), holding: false },
    lofi: {}
  })
  const controller = Object.create(FocusBlock.prototype)
  let hidden = 0
  const menu = { hidePopover() { hidden += 1 } }
  controller.element = { querySelectorAll: (selector) => selector.includes("[popover]") ? [menu] : [] }
  controller.lessonValue = "/lessons/1"
  globalThis.window = { scrollTo() {} }

  controller.begin({ currentTarget: { dataset: { title: "Forces" } } })

  assert.equal(hidden, 1, "begin hides open popovers")
  assert.deepEqual(begun, [ { title: "Forces", url: "/lessons/1" } ], "begin still starts the timer")
}
