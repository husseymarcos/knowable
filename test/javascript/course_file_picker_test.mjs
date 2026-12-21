import assert from "node:assert/strict"
import { readFileSync } from "node:fs"

const source = readFileSync(new URL("../../app/javascript/controllers/course_file_picker_controller.js", import.meta.url), "utf8")
const Picker = new Function("Controller", source.replace(/^import .*\n/, "").replace("export default class", "return class"))(class {})
globalThis.document = { createElement: () => ({}) }
globalThis.DataTransfer = class {
  files = []
  items = { add: (file) => this.files.push(file) }
}

const picker = new Picker()
picker.ruleValue = { remaining: 10, extensions: [".txt"], mime_types: ["text/plain"], max_bytes: 20, skip_hidden: true }
const file = (name, size = 10) => ({ name, size, type: "", webkitRelativePath: `Notes/${name}` })
picker.folderInputTarget = { files: [file("b.txt"), file("a.txt"), file("image.png"), file("large.txt", 30), file(".hidden.txt")], value: "folder" }
picker.hasInputTarget = true
picker.inputTarget = { value: "previous selection" }
picker.hasFolderInputTarget = true
picker.reviewDescriptionTarget = {}
picker.reviewCapacityTarget = {}
picker.confirmButtonTarget = { dataset: { label: "Upload" } }
picker.skippedTarget = {}
picker.skippedSummaryTarget = {}
picker.skippedListTarget = { replaceChildren(...items) { this.items = items } }
picker.reviewTarget = new EventTarget()
picker.reviewTarget.showModal = () => { picker.reviewTarget.open = true }
picker.reviewTarget.close = (value = "") => {
  picker.reviewTarget.returnValue = value
  picker.reviewTarget.open = false
  picker.reviewTarget.dispatchEvent(new Event("close"))
}

let submitted = 0
picker.element = { requestSubmit: () => submitted++ }
const upload = picker.submitFolder()
assert.equal(submitted, 0)
assert.equal(picker.reviewTarget.open, true)
assert.equal(picker.confirmButtonTarget.textContent, "Upload 2 files")
assert.equal(picker.skippedListTarget.items.length, 3)
assert.equal(picker.reviewCapacityTarget.hidden, true)
picker.confirmReview()
await upload
assert.equal(submitted, 1)
assert.deepEqual(picker.folderInputTarget.files.map(f => f.name), ["a.txt", "b.txt"])
assert.equal(picker.inputTarget.value, "")

// Escape closes a native dialog with no return value, just like Cancel.
const cancelled = picker.submitFolder()
assert.equal(picker.skippedTarget.hidden, true)
picker.reviewTarget.close()
await cancelled
assert.equal(submitted, 1)
assert.equal(picker.folderInputTarget.value, "")

let displayed
picker.render = files => { displayed = files }
picker.confirmButtonTarget.dataset.label = "Add"
const selection = picker.displayFolder()
assert.equal(picker.confirmButtonTarget.textContent, "Add 2 files")
picker.confirmReview()
await selection
assert.equal(displayed.length, 2)
assert.equal(submitted, 1)
// Oversized folders offer the first supported files that fit, rather than rejecting everything.
const folder = Array.from({ length: 16 }, (_, i) => file(`lecture-${String(i + 1).padStart(2, "0")}.txt`))
picker.folderInputTarget.files = [...folder].reverse().concat(file("image.png"), file("large.txt", 30), file(".hidden.txt"))
picker.folderInputTarget.value = "large folder"
picker.inputTarget.value = "keep until confirmed"
picker.confirmButtonTarget.dataset.label = "Upload"
const partialUpload = picker.submitFolder()
assert.equal(submitted, 1)
assert.equal(picker.confirmButtonTarget.textContent, "Upload 10 files")
assert.equal(picker.reviewCapacityTarget.hidden, false)
assert.match(picker.reviewDescriptionTarget.textContent, /first 10 of 16 supported files in filename order/)
assert.equal(picker.skippedListTarget.items.length, 9)
assert.deepEqual(picker.skippedListTarget.items.slice(3).map(item => item.textContent), folder.slice(10).map(f => f.webkitRelativePath))
assert.equal(picker.inputTarget.value, "keep until confirmed")
picker.confirmReview()
await partialUpload
assert.equal(submitted, 2)
assert.deepEqual(picker.folderInputTarget.files, folder.slice(0, 10))
assert.equal(picker.inputTarget.value, "")

// Respect remaining slots, including course creation's display-only mode and cancellation.
picker.ruleValue.remaining = 3
picker.folderInputTarget.files = folder
const partialDisplay = picker.displayFolder()
assert.equal(picker.skippedListTarget.items.length, 13)
picker.confirmReview()
await partialDisplay
assert.deepEqual(displayed, folder.slice(0, 3))
assert.equal(submitted, 2)
picker.folderInputTarget.files = folder
picker.inputTarget.value = "keep on cancel"
const cancelPartial = picker.submitFolder()
picker.cancelReview()
await cancelPartial
assert.equal(submitted, 2)
assert.equal(picker.folderInputTarget.value, "")
assert.equal(picker.inputTarget.value, "keep on cancel")

// A full course or unsupported-only folder still uses the branded notice.
picker.noticeTarget = { showModal() { this.open = true }, close() { this.open = false } }
picker.noticeTitleTarget = {}
picker.noticeDescriptionTarget = {}
picker.noticeCapacityTarget = {}
picker.noticeCountsTarget = {}
picker.noticeSelectedTarget = {}
picker.noticeAvailableTarget = {}
picker.ruleValue.remaining = 0
await picker.submitFolder()
assert.match(picker.noticeDescriptionTarget.textContent, /Remove existing coursework/)
assert.equal(picker.noticeAvailableTarget.textContent, 0)
assert.equal(picker.noticeCapacityTarget.hidden, false)
picker.closeNotice()

picker.folderInputTarget.files = [file("image.png")]
await picker.submitFolder()
assert.equal(picker.noticeTitleTarget.textContent, "No supported files found")
assert.equal(picker.noticeCountsTarget.hidden, true)
assert.equal(picker.noticeCapacityTarget.hidden, true)
assert.equal(submitted, 2)
picker.closeNotice()

// A folder at the exact limit still reaches review and can be confirmed.
picker.ruleValue.remaining = 2
picker.folderInputTarget.files = [file("a.txt"), file("b.txt")]
const atLimit = picker.submitFolder()
assert.equal(picker.reviewTarget.open, true)
picker.confirmReview()
await atLimit
assert.equal(submitted, 3)
assert.equal(picker.reviewCapacityTarget.hidden, true)

// A network failure leaves the picker on screen; it must stop saying "Uploading…"
// and clear the inputs so choosing the same file again starts a new upload.
picker.selectionTarget = { hidden: false, dataset: {}, scrollIntoView() {} }
picker.statusTarget = { textContent: "" }
picker.hasSelectionTarget = true
const chosen = [file("one.txt"), file("two.txt")]
picker.inputTarget.value = "one.txt"
picker.folderInputTarget.value = "Notes"
picker.uploadEnded({ target: picker.element, detail: { success: false } })
assert.equal(picker.selectionTarget.dataset.failed, "true")
assert.equal(picker.statusTarget.textContent, "Upload failed. Choose the files again to retry.")
assert.equal(picker.inputTarget.value, "")
assert.equal(picker.folderInputTarget.value, "")
picker.uploadEnded({ target: {}, detail: { success: false } })
assert.equal(picker.selectionTarget.dataset.failed, "true")
picker.submit({ currentTarget: { files: chosen.slice(0, 1) } })
assert.equal(picker.selectionTarget.dataset.failed, undefined)
assert.equal(picker.statusTarget.textContent, "Uploading 1 file…")
assert.equal(submitted, 4)
console.log("Folder review and branded rejection dialog: partial uploads, remaining slots, filtering, cancel/Escape, confirmation, and onboarding upload preview pass")
