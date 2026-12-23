import { Controller } from "@hotwired/stimulus"
import { fitsBoth, isSheet, placeCards } from "ui/nova_cards"
import { knownIdeas, markTerms } from "ui/nova_terms"

const POSES = { pending: "curious", generating: "curious", ready: "breakthrough", error: "puzzle" }

// Nova beside the lesson. The right card answers; the left card brings back something already learned.
export default class extends Controller {
  static values = { defaultOpen: Boolean }
  static targets = [
    "panel", "document", "stuck", "launcher", "messages", "history", "question", "section", "selection", "passage", "passageText", "about",
    "selectionPrompt", "recall", "recallTitle", "recallTerm", "recallMeaning", "recallSource"
  ]

  connect() {
    this.listeners = new AbortController()
    const listen = (target, name, handler, options = {}) => target.addEventListener(name, handler, { signal: this.listeners.signal, ...options })
    listen(document, "keydown", event => this.keydown(event))
    listen(document, "selectionchange", () => { clearTimeout(this.selectionTimer); this.selectionTimer = setTimeout(() => this.capture(), 120) })
    listen(document, "turbo:before-cache", () => { this.closeRecall(); this.close(); this.hideSelectionPrompt() })
    listen(window, "resize", () => { this.hideSelectionPrompt(); this.keepOne(); this.place() })
    listen(window, "scroll", () => this.hideSelectionPrompt(), { capture: true })
    listen(this.element, "click", event => this.clicked(event))
    this.helped = new Set()
    this.connected = true
    if (this.card && (location.hash === "#nova" || (this.defaultOpenValue && !isSheet(this.width)))) this.open()
  }

  disconnect() {
    this.connected = false
    this.listeners.abort()
    this.messagesObserver?.disconnect()
    clearTimeout(this.selectionTimer)
    window.CSS?.highlights?.delete("nova-passage")
  }

  get card() { return this.element.querySelector("#nova-panel") }
  get scroller() { return this.element.querySelector("#main-content") }
  get width() { return this.scroller?.clientWidth || window.innerWidth }
  get recallOpen() { return this.hasRecallTarget && !this.recallTarget.hidden }
  get ideas() { return this._ideas ||= this.hasRecallTarget ? JSON.parse(this.recallTarget.dataset.ideas) : [] }
  get lessonId() { return Number(this.recallTarget.dataset.lessonId) }

  // Right: the conversation.
  toggle(event) {
    event?.preventDefault()
    if (this.card?.hidden) this.open()
    else this.close()
  }

  open({ y = window.innerHeight * 0.22, box = null, focus = true } = {}) {
    if (!this.card) return
    this.returnFocus = document.activeElement
    if (this.recallOpen && !fitsBoth(this.width, this.lessonWidth)) this.closeRecall()
    this.y = box ? box.top - 6 : y
    this.latest = "right"
    this.card.hidden = false
    this.launcherTargets.forEach(button => button.setAttribute("aria-expanded", "true"))
    this.showAbout()
    this.place()
    this.keepInView(this.card, box)
    if (focus && this.hasQuestionTarget) this.questionTarget.focus({ preventScroll: true })
  }

  close() {
    if (!this.card || this.card.hidden) return
    this.shut(this.card)
    this.launcherTargets.forEach(button => button.setAttribute("aria-expanded", "false"))
    this.clearPassage()
  }

  suggest(event) { this.send(event.currentTarget.dataset.prompt) }

  send(text) {
    this.questionTarget.value = text
    this.questionTarget.form.requestSubmit()
  }

  sendOnEnter(event) {
    if (event.key !== "Enter" || event.shiftKey || event.isComposing) return
    event.preventDefault()
    event.target.form.requestSubmit()
  }

  grow(event) {
    const field = event.target
    field.style.height = "auto"
    field.style.height = `${Math.min(field.scrollHeight, 140)}px`
    this.place()
  }

  sent(event) {
    if (!event.detail.success) {
      this.aboutTarget.textContent = this.aboutTarget.dataset.failed
      return
    }
    this.clearPassage()
    this.refocus = matchMedia("(pointer: fine)").matches
  }

  // The composer is replaced after each question; carry on where the student was.
  questionTargetConnected(field) {
    if (!this.connected || this.card.hidden) return
    this.showAbout()
    if (this.refocus) field.focus({ preventScroll: true })
    this.refocus = false
  }

  messagesTargetConnected(list) {
    this.messagesObserver = new MutationObserver(() => this.showLatest())
    this.messagesObserver.observe(list, { childList: true, subtree: true })
    this.showLatest()
  }

  showLatest() {
    const messages = this.messagesTarget.querySelectorAll(".nova-message")
    if (this.count !== undefined && messages.length > this.count) delete this.card.dataset.fresh
    this.count = messages.length
    this.card.dataset.pose = POSES[messages[messages.length - 1]?.dataset.status] || "curious"
    this.card.classList.toggle("has-messages", messages.length > 0)
    if (this.hasHistoryTarget) this.historyTarget.hidden = messages.length < (this.card.dataset.fresh ? 1 : 2)
    this.place()
  }

  toggleHistory() {
    const open = this.card.classList.toggle("is-history")
    this.historyTarget.setAttribute("aria-pressed", String(open))
    this.messagesTarget.scrollTop = this.messagesTarget.scrollHeight
    this.place()
  }

  editLesson(event) {
    this.open()
    if (!this.questionTarget.value.trim()) this.questionTarget.value = event.currentTarget.dataset.prompt
  }

  explainBack(event) {
    const button = event.currentTarget
    this.setPassage(button.dataset.question, this.sectionOf(button))
    this.questionTarget.placeholder = this.questionTarget.dataset.explainBack
    this.open({ box: button.parentElement.getBoundingClientRect() })
  }

  // The part being read, so an edit or a question lands on the right one.
  showAbout() {
    if (!this.hasSectionTarget || !this.passageTarget.hidden) return
    const parts = this.documentTargets.filter(part => part.dataset.section)
    const reading = parts.filter(part => part.getBoundingClientRect().top < window.innerHeight * 0.5).at(-1) || parts[0]
    this.sectionTarget.value = reading?.dataset.section || "0"
    const heading = reading?.querySelector("h2")?.textContent.trim()
    this.aboutTarget.textContent = heading ? this.aboutTarget.dataset.text.replace("SECTION", heading) : ""
  }

  // A selected passage.
  preserveSelection(event) { event.preventDefault() }

  hideSelectionPrompt() {
    if (this.hasSelectionPromptTarget) this.selectionPromptTarget.hidden = true
    this.pendingSelection = null
  }

  capture() {
    if (!this.hasSelectionPromptTarget || this.selectionPromptTarget.contains(document.activeElement)) return
    const selection = window.getSelection()
    const range = selection?.rangeCount && !selection.isCollapsed ? selection.getRangeAt(0) : null
    const text = range && this.documentTargets.some(part => part.contains(range.startContainer)) && this.documentTargets.some(part => part.contains(range.endContainer))
      ? selection.toString().trim().slice(0, 4000) : ""
    if (!text) return this.hideSelectionPrompt()

    this.pendingSelection = { range: range.cloneRange(), text, section: this.sectionOf(range.startContainer) }
    const prompt = this.selectionPromptTarget, box = range.getBoundingClientRect()
    prompt.hidden = false
    const edge = this.panelTarget.getBoundingClientRect().right
    const left = isSheet(this.width) ? box.left + box.width / 2 - prompt.offsetWidth / 2 : edge - 18
    const top = isSheet(this.width) ? box.bottom + 12 : box.top - 8
    prompt.style.left = `${Math.max(10, Math.min(left, this.width - prompt.offsetWidth - 12))}px`
    prompt.style.top = `${Math.max(64, Math.min(top, window.innerHeight - prompt.offsetHeight - 12))}px`
  }

  askSelection(event) {
    const picked = this.pendingSelection
    if (!picked) return
    const prompt = event.currentTarget.dataset.prompt
    const box = picked.range.getBoundingClientRect()
    this.setPassage(picked.text, picked.section)
    if (window.CSS?.highlights && window.Highlight) window.CSS.highlights.set("nova-passage", new window.Highlight(picked.range))
    this.hideSelectionPrompt()
    window.getSelection()?.removeAllRanges()
    this.open({ box, focus: !prompt })
    if (prompt) this.send(prompt)
  }

  setPassage(text, section) {
    this.selectionTarget.value = text
    this.sectionTarget.value = section
    this.passageTextTarget.textContent = text
    this.passageTarget.hidden = false
    this.aboutTarget.textContent = ""
    this.card.dataset.fresh = "true"
    this.showLatest()
  }

  clearPassage() {
    window.CSS?.highlights?.delete("nova-passage")
    if (this.card) delete this.card.dataset.fresh
    if (!this.hasPassageTarget) return
    this.selectionTarget.value = ""
    this.passageTextTarget.textContent = ""
    this.passageTarget.hidden = true
    this.showAbout()
  }

  // Left: something from earlier.
  documentTargetConnected(part) {
    if (!this.hasRecallTarget) return
    // A problem comes after its part, so that part's own terms count as learned.
    // The opening lines come before every part, so only earlier lessons count there.
    const section = part.id === "lesson-part-intro" ? -1 : part.dataset.section ? Number(part.dataset.section) : this.sectionAfter(part)
    markTerms(part, knownIdeas(this.ideas, this.lessonId, section))
  }

  // Two misses in a row bring back the idea the problem leans on. Not on a small screen, where it would cover the problem.
  stuckTargetConnected(problem) {
    if (!this.connected || this.helped.has(problem.id) || isSheet(this.width)) return
    const section = Number(problem.dataset.section ?? -1)
    const idea = this.ideas.find(item => item.lesson_id === this.lessonId && item.section === section) || problem.querySelector(".nova-term")?.idea
    if (!idea) return
    this.helped.add(problem.id)
    this.remind(idea, problem.getBoundingClientRect(), { help: true })
  }

  remind(idea, box, { help = false, focus = false } = {}) {
    if (!fitsBoth(this.width, this.lessonWidth)) this.close()
    this.idea = idea
    this.cameFrom = null
    const own = idea.lesson_id === this.lessonId
    this.recallTitleTarget.textContent = this.recallTitleTarget.dataset[help ? "help" : "remember"]
    this.recallTermTarget.textContent = idea.term
    this.recallMeaningTarget.textContent = idea.meaning
    const source = this.recallSourceTarget
    source.textContent = source.dataset[own ? "here" : "there"].replace("SOURCE", idea.source)
    source.href = `${own ? "" : this.recallTarget.dataset.lessonPath.replace("LESSON", idea.lesson_id)}#lesson-part-${idea.section}`
    this.recallTarget.hidden = false
    this.recallY = box.top - 6
    this.latest = "left"
    this.place()
    this.keepInView(this.recallTarget, box)
    if (focus) this.recallTarget.querySelector("button").focus({ preventScroll: true })
  }

  closeRecall() {
    if (!this.recallOpen) return
    this.element.querySelectorAll(".nova-term.is-open").forEach(term => term.classList.remove("is-open"))
    this.shut(this.recallTarget)
  }

  followRecall(event) {
    if (this.idea.lesson_id !== this.lessonId) return
    event.preventDefault()
    const source = this.recallSourceTarget, behavior = matchMedia("(prefers-reduced-motion: reduce)").matches ? "auto" : "smooth"
    if (this.cameFrom === null) {
      this.cameFrom = this.scroller.scrollTop
      this.sourceText = source.textContent
      source.textContent = source.dataset.back
      this.element.querySelector(`#lesson-part-${this.idea.section}`)?.scrollIntoView({ block: "start", behavior })
    } else {
      this.scroller.scrollTo({ top: this.cameFrom, behavior })
      this.cameFrom = null
      source.textContent = this.sourceText
    }
  }

  askRecall() {
    const box = this.recallTarget.getBoundingClientRect()
    this.setPassage(this.idea.term, this.idea.lesson_id === this.lessonId ? this.idea.section : 0)
    this.open({ y: box.top })
  }

  // Both cards.
  // Without room for two, the one used last stays.
  keepOne() {
    if (!this.card || this.card.hidden || !this.recallOpen || fitsBoth(this.width, this.lessonWidth)) return
    if (this.latest === "left") this.close()
    else this.closeRecall()
  }

  get lessonWidth() { return this.hasPanelTarget ? this.panelTarget.offsetWidth : this.width }

  place() {
    if (!this.card || !this.connected) return
    const right = !this.card.hidden && { y: this.y, height: this.card.offsetHeight }
    const left = this.recallOpen && { y: this.recallY, height: this.recallTarget.offsetHeight }
    const at = placeCards({ width: this.width, height: window.innerHeight, lesson: this.lessonWidth, right, left })
    this.element.style.setProperty("--nova-slide", `${at.slide}px`)
    this.element.classList.toggle("nova-out", Boolean(right || left))
    ;[[this.card, at.right, "right"], [this.hasRecallTarget && this.recallTarget, at.left, "left"]].forEach(([card, spot, side]) => {
      if (!card || card.hidden) return
      card.classList.toggle("is-sheet", at.sheet)
      card.classList.toggle("is-quiet", Boolean(right && left) && this.latest !== side)
      card.style.left = spot ? `${spot.left}px` : ""
      card.style.top = spot ? `${spot.top}px` : ""
      card.style.width = spot ? `${spot.width}px` : ""
    })
  }

  // A sheet sits at the bottom, so bring what it is about above it.
  keepInView(card, box) {
    if (!box || !card.classList.contains("is-sheet")) return
    const over = box.bottom - (window.innerHeight - card.offsetHeight - 56)
    if (over > 0) this.scroller.scrollBy({ top: Math.min(over, box.top - 80) })
  }

  shut(card) {
    const hadFocus = card.contains(document.activeElement)
    card.hidden = true
    this.latest = card === this.card ? "left" : "right"
    if (hadFocus && this.returnFocus?.isConnected) this.returnFocus.focus({ preventScroll: true })
    this.place()
  }

  clicked(event) {
    const term = event.target.closest(".nova-term")
    if (term) {
      if (!window.getSelection().isCollapsed) return
      event.preventDefault()
      return this.toggleTerm(term)
    }
    const kept = ".nova-card, .nova-pill, .nova-launcher, [data-action*='nova#']"
    if (event.detail && isSheet(this.width) && !event.target.closest(kept) && event.target.isConnected) { this.close(); this.closeRecall() }
  }

  toggleTerm(term, options) {
    const wasOpen = term.classList.contains("is-open")
    this.closeRecall()
    if (wasOpen) return
    this.returnFocus = term
    this.remind(term.idea, term.getBoundingClientRect(), options)
    term.classList.add("is-open")
  }

  keydown(event) {
    if (event.target.matches?.(".nova-term") && ["Enter", " "].includes(event.key)) {
      event.preventDefault()
      return this.toggleTerm(event.target, { focus: true })
    }
    const typing = event.target.closest?.("input, textarea, select, [contenteditable]")
    if (((event.metaKey || event.ctrlKey) && !event.shiftKey && event.key.toLowerCase() === "j") || (event.key === "/" && !typing && this.card)) return this.toggle(event)
    if (event.key !== "Escape" || document.querySelector("dialog[open], :popover-open")) return
    if (this.hasSelectionPromptTarget && !this.selectionPromptTarget.hidden) {
      this.hideSelectionPrompt()
      window.getSelection()?.removeAllRanges()
    } else if (this.latest === "left" && this.recallOpen) this.closeRecall()
    else if (this.card && !this.card.hidden) this.close()
    else this.closeRecall()
  }

  sectionOf(node) {
    const element = node.nodeType === 1 ? node : node.parentElement
    return element?.closest("[data-section]")?.dataset.section || "0"
  }

  sectionAfter(node) {
    const problem = node.closest(".lesson-problem[data-section]")
    return problem ? Number(problem.dataset.section) + 1 : Infinity
  }
}
