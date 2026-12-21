import assert from "node:assert/strict"
import { readFileSync } from "node:fs"

const source = readFileSync(new URL("../../app/javascript/controllers/summary_progress_controller.js", import.meta.url), "utf8")
const Progress = new Function("Controller", source.replace(/^import .*\n/gm, "").replace("export default class", "return class"))(class {})
const controller = new Progress()
controller.startedAtValue = "1970-01-01T00:00:00Z"
controller.durationValue = 90000
controller.barTarget = { style: {} }
controller.trackTarget = { setAttribute() {} }
for (const [seconds, minutes, finished] of [["About %{count} seconds left", "About %{count} minutes left", "Finishing up"], ["Quedan unos %{count} segundos", "Quedan unos %{count} minutos", "Terminando"]]) {
  controller.remainingTarget = { dataset: { seconds, minutes, finished } }
  for (const [now, expected] of [[0, minutes.replace("%{count}", 2)], [70000, seconds.replace("%{count}", 30)], [90000, finished]]) {
    Date.now = () => now
    controller.update()
    assert.equal(controller.remainingTarget.textContent, expected)
  }
}
