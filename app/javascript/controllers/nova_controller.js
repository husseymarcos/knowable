import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static values = { defaultOpen: Boolean }
  static targets = ["document", "selection", "section", "passage", "question", "launcher", "mode", "messages", "expand", "selectionPrompt", "passageText", "picker"]

  get storageKey() {
    return `nova-${this.element.querySelector("#nova-panel")?.dataset.novaContext || "lesson"}`
  }

  // The panel state owns its effects. Actions never reconcile CSS, accessibility
  // and persistence separately; selection mechanics remain independent below.
  get panelState() {
    return this._panelState ||= { open: false, mode: "sidebar", expanded: false }
  }

  updatePanel(changes = {}, { focus = false } = {}) {
    const panel = this.element.querySelector("#nova-panel")
    if (!panel) return
    const wasOpen = this.panelState.open
    Object.assign(this.panelState, changes)
    const { open, mode, expanded } = this.panelState
    const sidebar = open && mode === "sidebar"
    const mobile = open && matchMedia("(max-width:760px)").matches
    if (open && !wasOpen) this.returnFocus = document.activeElement

    panel.hidden = !open
    this.element.classList.toggle("nova-quick", open && !sidebar)
    this.element.classList.toggle("nova-split", sidebar)
    this.element.classList.toggle("nova-expanded", sidebar && expanded)
    this.element.querySelector("#lesson")?.classList.toggle("lesson-nova-open", sidebar)
    this.modeTargets?.forEach(button => button.setAttribute("aria-pressed", String(mode === "sidebar")))
    this.expandTargets?.forEach(button => button.setAttribute("aria-pressed", String(sidebar && expanded)))
    this.launcherTargets?.forEach(button => button.setAttribute("aria-expanded", String(open)))
    this.element.querySelector("#open-nova")?.setAttribute("aria-expanded", String(open))
    const main = this.element.querySelector("#main-content")
    if (main) main.inert = mobile
    if (mobile) { panel.setAttribute("role", "dialog"); panel.setAttribute("aria-modal", "true") }
    else { panel.removeAttribute("role"); panel.removeAttribute("aria-modal") }
    try { sessionStorage.setItem(this.storageKey, JSON.stringify({ open, mode })) } catch { /* Storage is optional. */ }

    if (open && (focus || !wasOpen)) {
      this.element.querySelector("textarea[name='nova_message[request_text]']")?.focus({ preventScroll: true })
    } else if (!open && wasOpen) {
      if (this.returnFocus?.isConnected && this.returnFocus.getClientRects().length) this.returnFocus.focus()
      else this.element.querySelector("#nova-quick-question")?.focus()
    }
  }

  expand() {
    this.updatePanel({ mode: "sidebar", expanded: !this.panelState.expanded })
  }

  toggle(event) {
    event?.preventDefault()
    if (this.panelState.open) this.close()
    else this.open(event)
  }

  toggleMode() {
    this.updatePanel({ mode: this.panelState.mode === "quick" ? "sidebar" : "quick", expanded: false })
  }

  quickReply() {
    this.updatePanel({ open: true, mode: "quick", expanded: false })
  }

  sendOnEnter(event) {
    if (event.key === "Enter" && !event.shiftKey && !event.isComposing) {
      event.preventDefault()
      event.target.form.requestSubmit()
    }
  }

  grow(event) {
    const field = event.target
    field.style.height = "auto"
    field.style.height = `${Math.min(field.scrollHeight, 140)}px`
  }

  suggest(event) {
    this.questionTarget.value = event.currentTarget.dataset.prompt
    this.questionTarget.form.requestSubmit()
  }

  pickSection(event) {
    if (this.hasSectionTarget) this.sectionTarget.value = event.currentTarget.value
  }

  sent(event) {
    if (!event.detail.success) return
    this.clearPassage()
    this.focusAfterStream = true
  }

  messagesTargetConnected(element) {
    if (element.querySelector("article")) element.scrollTop = element.scrollHeight
  }

  open(event) {
    event?.preventDefault()
    if (this.element.querySelector("#nova-panel")) {
      if (event) {
        const quickQuestion = this.element.querySelector("#nova-quick-question")
        if (quickQuestion?.value && this.hasQuestionTarget) {
          this.questionTarget.value = quickQuestion.value
          quickQuestion.value = ""
        }
      }
      this.updatePanel({ open: true, ...(event ? { mode: "sidebar" } : {}) }, { focus: true })
      return
    }
    const companion = this.element.querySelector(".nova-companion")
    if (!companion) return
    companion.open = true
    this.element.querySelector("textarea[name='nova_message[request_text]']")?.focus({ preventScroll: true })
  }

  editLesson(event) {
    this.open(event)
    if (this.hasQuestionTarget && !this.questionTarget.value.trim()) {
      this.questionTarget.value = event.currentTarget.dataset.prompt
      this.questionTarget.focus()
    }
  }

  close() {
    this.updatePanel({ open: false, expanded: false })
  }

  preserveSelection(event) {
    event.preventDefault()
  }

  hideSelectionPrompt() {
    if (this.hasSelectionPromptTarget) this.selectionPromptTarget.hidden = true
    this.pendingSelection = null
  }

  showSelectionPrompt(range, text, sectionIndex) {
    if (!this.hasSelectionPromptTarget) return
    this.pendingSelection = { range: range.cloneRange(), text, sectionIndex }
    const prompt = this.selectionPromptTarget
    prompt.hidden = false
    const rect = range.getBoundingClientRect()
    const width = prompt.offsetWidth, height = prompt.offsetHeight
    const left = Math.max(12, Math.min(rect.left + rect.width / 2 - width / 2, window.innerWidth - width - 12))
    const above = rect.top - height - 10
    const top = above >= 12 ? above : Math.min(rect.bottom + 10, window.innerHeight - height - 12)
    prompt.style.left = `${left}px`
    prompt.style.top = `${Math.max(12, top)}px`
  }

  askSelection(event) {
    const selected = this.pendingSelection
    if (!selected) return
    this.selectionTarget.value = selected.text
    if (this.hasSectionTarget) this.sectionTarget.value = selected.sectionIndex
    this.passageTextTarget.textContent = selected.text
    this.passageTarget.hidden = false
    if (window.CSS?.highlights && window.Highlight) {
      window.CSS.highlights.set("nova-passage", new window.Highlight(selected.range))
    }
    this.hideSelectionPrompt()
    window.getSelection()?.removeAllRanges()
    this.open(event)
  }

  clearPassage() {
    this.selectionTarget.value = ""
    if (this.hasSectionTarget) this.sectionTarget.value = "0"
    this.passageTextTarget.textContent = ""
    this.passageTarget.hidden = true
    window.CSS?.highlights?.delete("nova-passage")
  }

  connect() {
    this.panelKeyboard = event => {
      if (event.key === "Escape" && this.hasSelectionPromptTarget && !this.selectionPromptTarget.hidden) {
        event.preventDefault()
        this.hideSelectionPrompt()
        return
      }
      const panel = this.element.querySelector("#nova-panel")
      if (!panel || panel.hidden) return
      if (event.key === "Escape") { event.preventDefault(); this.close() }
      if (event.key === "Tab" && matchMedia("(max-width:760px)").matches) {
        const controls = Array.from(panel.querySelectorAll("button,input,textarea,select,summary,a[href],[tabindex='0']")).filter(control => control.getClientRects().length && !control.disabled)
        const first = controls[0], last = controls.at(-1)
        if (event.shiftKey && document.activeElement === first) { event.preventDefault(); last?.focus() }
        else if (!event.shiftKey && document.activeElement === last) { event.preventDefault(); first?.focus() }
      }
    }
    this.element.addEventListener("keydown", this.panelKeyboard)
    this.shortcut = event => {
      if ((event.metaKey || event.ctrlKey) && !event.shiftKey && event.key.toLowerCase() === "j") {
        event.preventDefault()
        this.toggle()
      }
    }
    document.addEventListener("keydown", this.shortcut)
    this.streamRendered = () => {
      if (this.hasMessagesTarget) this.messagesTarget.scrollTop = this.messagesTarget.scrollHeight
      if (!this.focusAfterStream) return
      this.focusAfterStream = false
      this.element.querySelector("textarea[name='nova_message[request_text]']")?.focus({ preventScroll: true })
    }
    document.addEventListener("turbo:after-stream-render", this.streamRendered)
    this.panelViewport = () => this.updatePanel()
    window.addEventListener("resize", this.panelViewport)
    let saved
    try { saved = JSON.parse(sessionStorage.getItem(this.storageKey) || "null") } catch { /* Storage is optional. */ }
    this._panelState = { open: false, mode: saved?.mode === "quick" ? "quick" : "sidebar", expanded: false }
    const open = this.element.querySelector("#nova-panel") && (location.hash === "#nova" || !!saved?.open || (!saved && this.defaultOpenValue && !matchMedia("(max-width:760px)").matches))
    this.updatePanel({ open: !!open })
    this.rememberPanel = () => this.updatePanel()
    document.addEventListener("turbo:before-cache", this.rememberPanel)
    this.capture = () => {
      if (this.hasSelectionPromptTarget && this.selectionPromptTarget.contains(document.activeElement)) return
      const selection = window.getSelection()
      if (!selection?.rangeCount || selection.isCollapsed || !this.hasDocumentTarget || !this.hasSelectionTarget) {
        this.hideSelectionPrompt()
        return
      }
      const range = selection.getRangeAt(0)
      // Only a selection wholly inside the explanation can become question context.
      if (!this.documentTarget.contains(range.startContainer) || !this.documentTarget.contains(range.endContainer)) {
        this.hideSelectionPrompt()
        return
      }
      const text = selection.toString().trim().slice(0, 4000)
      if (!text) { this.hideSelectionPrompt(); return }
      const node = range.startContainer.nodeType === 1 ? range.startContainer : range.startContainer.parentElement
      const section = node?.closest("section[id^='lesson-section-']")
      this.showSelectionPrompt(range, text, section?.id.replace("lesson-section-", "") || "0")
    }
    this.selectionChanged = () => {
      clearTimeout(this.selectionTimer)
      this.selectionTimer = setTimeout(this.capture, 120)
    }
    this.dismissSelection = () => this.hideSelectionPrompt()
    this.element.addEventListener("pointerup", this.capture)
    this.element.addEventListener("keyup", this.capture)
    document.addEventListener("selectionchange", this.selectionChanged)
    window.addEventListener("scroll", this.dismissSelection, true)
    window.addEventListener("resize", this.dismissSelection)
  }

  disconnect() {
    clearTimeout(this.selectionTimer)
    window.CSS?.highlights?.delete("nova-passage")
    document.removeEventListener("selectionchange", this.selectionChanged)
    window.removeEventListener("scroll", this.dismissSelection, true)
    window.removeEventListener("resize", this.dismissSelection)
    this.element.removeEventListener("keydown", this.panelKeyboard)
    document.removeEventListener("keydown", this.shortcut)
    document.removeEventListener("turbo:after-stream-render", this.streamRendered)
    window.removeEventListener("resize", this.panelViewport)
    const main = this.element.querySelector("#main-content")
    if (main) main.inert = false
    document.removeEventListener("turbo:before-cache", this.rememberPanel)
    this.element.removeEventListener("pointerup", this.capture)
    this.element.removeEventListener("keyup", this.capture)
  }
}
