import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["input", "folderInput", "folderTrigger", "emptyState", "list", "selection", "status", "review", "reviewDescription", "reviewCapacity", "skipped", "skippedSummary", "skippedList", "confirmButton", "notice", "noticeTitle", "noticeDescription", "noticeCapacity", "noticeCounts", "noticeSelected", "noticeAvailable"]
  // One value, straight from Material::Intake.picker_payload. The browser cannot know what is
  // inside a file, so this catches obvious mistakes before a slow upload — the server is the rule.
  static values = { rule: Object }

  connect() {
    if (this.hasFolderInputTarget && !("webkitdirectory" in this.folderInputTarget)) this.folderTriggerTarget.hidden = true
    this.element.addEventListener("turbo:submit-end", this.uploadEnded)
  }

  disconnect() {
    this.element.removeEventListener("turbo:submit-end", this.uploadEnded)
  }

  submit({ currentTarget }) {
    this.clearOtherInput(currentTarget)
    this.previewSelection(currentTarget.files)
    this.element.requestSubmit()
  }

  async submitFolder() {
    const files = await this.prepareFolder()
    if (!files) return

    this.previewSelection(files)
    this.element.requestSubmit()
  }

  display({ currentTarget }) {
    this.clearOtherInput(currentTarget)
    this.render(Array.from(currentTarget.files))
  }

  async displayFolder() {
    const files = await this.prepareFolder()
    if (files) this.render(files)
  }

  async prepareFolder() {
    const files = Array.from(this.folderInputTarget.files).sort((a, b) => this.path(a).localeCompare(this.path(b)))
    if (files.length === 0) return null
    const accepted = files.filter((file) => this.accepts(file))
    const skipped = files.filter((file) => !this.accepts(file))

    if (accepted.length === 0) return this.rejectFolder("No supported files found", "Choose a folder with PDF, DOCX, PPTX, Markdown, or text files up to 20 MB each.")
    if (this.ruleValue.remaining <= 0) {
      return this.rejectFolder("Your course is full", "Remove existing coursework to make room before adding more files. Nothing has been uploaded.", accepted.length)
    }

    const selected = accepted.slice(0, this.ruleValue.remaining)
    const overflow = accepted.slice(selected.length)
    if (!await this.reviewFolder(selected, [...skipped, ...overflow], overflow.length)) return this.rejectFolder()

    const selection = new DataTransfer()
    selected.forEach((file) => selection.items.add(file))
    this.folderInputTarget.files = selection.files
    this.clearOtherInput(this.folderInputTarget)
    return selected
  }

  accepts(file) {
    // Hidden files: a client policy with no server counterpart, because a webkitdirectory upload
    // sends the bare filename and the server never sees the path.
    if (this.ruleValue.skip_hidden && this.path(file).split("/").some((part) => part.startsWith("."))) return false
    // Accept on extension OR declared type. A renamed file passes both checks and is refused on
    // arrival, which is the honest limit of what a browser can know.
    if (!this.ruleValue.extensions.includes(this.extension(file)) && !this.ruleValue.mime_types.includes(file.type)) return false
    return file.size <= this.ruleValue.max_bytes
  }

  extension(file) {
    return file.name.includes(".") ? `.${file.name.split(".").pop().toLowerCase()}` : ""
  }

  reviewFolder(accepted, skipped, overflowCount = 0) {
    const count = `${accepted.length} file${accepted.length === 1 ? "" : "s"}`
    this.reviewCapacityTarget.hidden = overflowCount === 0
    this.reviewDescriptionTarget.textContent = overflowCount > 0
      ? `We’ll add the first ${accepted.length} of ${accepted.length + overflowCount} supported files in filename order. The other ${overflowCount} will be left out because this course has room for ${count}.`
      : `${count} ready to add to your coursework. ${this.ruleValue.remaining} file slots available in this course.`
    this.confirmButtonTarget.textContent = `${this.confirmButtonTarget.dataset.label} ${count}`
    this.skippedTarget.hidden = skipped.length === 0
    this.skippedTarget.open = false
    this.skippedSummaryTarget.textContent = `${skipped.length} file${skipped.length === 1 ? "" : "s"} will be skipped`
    this.skippedListTarget.replaceChildren(...skipped.map((file) => {
      const item = document.createElement("li")
      item.textContent = this.path(file)
      return item
    }))
    this.reviewTarget.returnValue = ""
    return new Promise((resolve) => {
      this.reviewTarget.addEventListener("close", () => resolve(this.reviewTarget.returnValue === "confirm"), { once: true })
      this.reviewTarget.showModal()
    })
  }

  confirmReview() {
    this.reviewTarget.close("confirm")
  }

  cancelReview() {
    this.reviewTarget.close()
  }

  rejectFolder(title, message, count) {
    this.folderInputTarget.value = ""
    if (title) {
      this.noticeTitleTarget.textContent = title
      this.noticeDescriptionTarget.textContent = message
      this.noticeCapacityTarget.hidden = count === undefined
      this.noticeCountsTarget.hidden = count === undefined
      this.noticeSelectedTarget.textContent = count
      this.noticeAvailableTarget.textContent = this.ruleValue.remaining
      this.noticeTarget.showModal()
    }
    return null
  }

  closeNotice() {
    this.noticeTarget.close()
  }

  chooseIndividualFiles() {
    this.closeNotice()
    this.inputTarget.click()
  }

  clearOtherInput(selectedInput) {
    if (this.hasInputTarget && selectedInput !== this.inputTarget) this.inputTarget.value = ""
    if (this.hasFolderInputTarget && selectedInput !== this.folderInputTarget) this.folderInputTarget.value = ""
  }

  path(file) {
    return file.webkitRelativePath || file.name
  }

  render(files) {
    this.listTarget.replaceChildren(...files.map((file) => this.fileItem(file)))
    if (this.hasEmptyStateTarget) this.emptyStateTarget.hidden = files.length > 0
    if (this.hasSelectionTarget) this.selectionTarget.hidden = files.length === 0
  }

  // Onboarding uploads on selection, so the chosen files stay on screen while the
  // request is in flight instead of the page looking untouched.
  previewSelection(files) {
    if (!this.hasSelectionTarget) return

    const selected = Array.from(files)
    this.render(selected)
    delete this.selectionTarget.dataset.failed
    this.statusTarget.textContent = `Uploading ${selected.length} file${selected.length === 1 ? "" : "s"}…`
    this.selectionTarget.hidden = false
    this.reveal(this.selectionTarget)
  }

  // A failed request never gets a Turbo Stream back, so say so instead of leaving
  // "Uploading…" on screen forever. Clearing the inputs makes choosing the same
  // files again fire a new change event.
  uploadEnded = (event) => {
    if (event.target !== this.element || event.detail.success || !this.hasSelectionTarget) return

    this.selectionTarget.dataset.failed = "true"
    this.statusTarget.textContent = "Upload failed. Choose the files again to retry."
    if (this.hasInputTarget) this.inputTarget.value = ""
    if (this.hasFolderInputTarget) this.folderInputTarget.value = ""
  }

  reveal(element) {
    const behavior = globalThis.matchMedia?.("(prefers-reduced-motion: reduce)").matches ? "auto" : "smooth"
    element.scrollIntoView({ block: "nearest", behavior })
  }

  fileItem(file) {
    const item = document.createElement("li")
    const name = document.createElement("span")
    const meta = document.createElement("span")
    // The divisor comes from the module, so this matches the server's own human sizes.
    const base = this.ruleValue.size_base
    const size = file.size < base * base
      ? `${Math.max(1, Math.round(file.size / base))} KB`
      : `${(file.size / (base * base)).toFixed(1)} MB`

    item.className = "selected-file"
    name.className = "selected-file-name"
    meta.className = "selected-file-meta"
    name.textContent = this.path(file)
    meta.textContent = size
    item.append(name, meta)
    return item
  }
}
