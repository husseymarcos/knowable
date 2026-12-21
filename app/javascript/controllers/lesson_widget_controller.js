import { Controller } from "@hotwired/stimulus"

// Hydrates the declarative widget markup a lesson generator emits. Without JS
// the same markup is a readable article: nothing essential starts hidden here.
export default class extends Controller {
  connect() {
    this.type = this.element.dataset.widget
    this.calm = window.matchMedia?.("(prefers-reduced-motion: reduce)").matches ?? false
    this.timers = []
    this.drag = null
    this.element.dataset.ready = "true"
    this.onClick = event => this.handleClick(event)
    this.onPointerDown = event => this.handlePointerDown(event)
    this.onPointerMove = event => this.handlePointerMove(event)
    this.onPointerUp = event => this.handlePointerUp(event)
    this.onKeyDown = event => this.handleKeyDown(event)
    this.onStreak = event => this.showStreak(event.detail.streak)
    this.element.addEventListener("click", this.onClick)
    this.element.addEventListener("pointerdown", this.onPointerDown)
    this.element.addEventListener("keydown", this.onKeyDown)
    this.element.addEventListener("lesson-widget:streak", this.onStreak)
    this.setup()
  }

  disconnect() {
    this.element.removeEventListener("click", this.onClick)
    this.element.removeEventListener("pointerdown", this.onPointerDown)
    this.element.removeEventListener("keydown", this.onKeyDown)
    this.element.removeEventListener("lesson-widget:streak", this.onStreak)
    this.endDrag()
    this.timers.forEach(id => clearTimeout(id))
    this.timers = []
  }

  get correctLabel() { return this.element.dataset.correctLabel || "✓" }
  get incorrectLabel() { return this.element.dataset.incorrectLabel || "↺" }

  setup() {
    this.hide("[data-after]")
    this.hide("[data-typing]")
    this.hide("[data-reply]")
    this.hide("[data-note]")
    this.hide("[data-last]")
    this.hide("[data-reveal]")
    this.hide("[data-streak]")
    this.element.querySelectorAll("[data-feedback], [data-reveal], [data-score]").forEach(node => node.setAttribute("aria-live", "polite"))

    if (this.type === "key") {
      this.masks().forEach(mask => mask.setAttribute("aria-pressed", "false"))
    } else if (this.type === "judge") {
      this.judgeTotal = this.element.querySelectorAll("[data-card]").length
      this.judgeDone = 0
      this.judgeRight = 0
    } else if (this.type === "sort") {
      this.sortTotal = this.element.querySelectorAll("[data-pool] [data-item]").length
      this.sortRight = 0
    } else if (this.type === "steps") {
      this.stepsSeen = 0
      this.stepsTotal = this.element.querySelectorAll("[data-hot]").length + (this.element.querySelector("[data-last]") ? 1 : 0)
    } else if (this.type === "predict") {
      this.confidence = 50
      this.setConfidence(50)
    } else if (this.type === "meter") {
      this.meterMax = this.element.querySelectorAll("[data-task]").length
      this.setMeter(1)
    } else if (this.type === "match") {
      this.matchPairs = []
      this.matchTotal = this.element.querySelectorAll("[data-left]").length
      this.createLines()
      this.onResize = () => this.drawLines()
      window.addEventListener("resize", this.onResize)
    }
  }

  // One delegated handler per widget type keeps the generated markup free of
  // data-action attributes.
  handleClick(event) {
    const target = event.target
    if (this.type === "key") {
      const mask = target.closest("[data-mask]")
      if (mask && !mask.classList.contains("is-revealed")) this.revealMask(mask)
    } else if (this.type === "judge") {
      const vote = target.closest("[data-vote]")
      if (vote) this.judge(this.topCard(), vote.dataset.vote)
    } else if (this.type === "sort") {
      if (this.suppressClick) { this.suppressClick = false; return }
      const chip = target.closest("[data-pool] [data-item]")
      const bucket = target.closest("[data-bucket]")
      if (chip) this.selectChip(chip)
      else if (bucket) {
        const selected = this.element.querySelector("[data-pool] [data-item].is-selected")
        if (selected) this.drop(selected, bucket)
      }
    } else if (this.type === "steps") {
      if (target.closest("[data-play]")) this.playSteps()
      const hot = target.closest("[data-hot]")
      if (hot && !hot.classList.contains("is-seen")) this.revealHot(hot)
      if (target.closest("[data-last]")) this.revealLast()
    } else if (this.type === "predict" || this.type === "check") {
      const option = target.closest("[data-option]")
      if (option && !option.disabled) this.answer(option)
    } else if (this.type === "meter") {
      const task = target.closest("[data-task]")
      if (task) this.setMeter(Number(task.dataset.task))
    } else if (this.type === "match") {
      const left = target.closest("[data-left]")
      const right = target.closest("[data-right]")
      if (left && !left.classList.contains("is-done")) this.selectLeft(left)
      else if (right && !right.classList.contains("is-done")) this.match(right)
    }
  }

  handlePointerDown(event) {
    if (this.type === "judge") {
      const card = event.target.closest("[data-card]")
      if (card && card === this.topCard() && !this.element.querySelector(".lw-stamp")) this.startJudge(event, card)
    } else if (this.type === "sort") {
      const chip = event.target.closest("[data-pool] [data-item]")
      if (chip) this.startSort(event, chip)
    } else if (this.type === "predict") {
      if (event.target.closest("[data-confidence-slider]")) this.startSlider(event)
    }
  }

  handlePointerMove(event) {
    if (!this.drag) return
    if (this.drag.kind === "judge") this.moveJudge(event)
    else if (this.drag.kind === "sort") this.moveSort(event)
    else if (this.drag.kind === "slider") this.slide(event)
  }

  handlePointerUp(event) {
    if (!this.drag) return
    if (this.drag.kind === "judge") this.endJudge(event)
    else if (this.drag.kind === "sort") this.endSort(event)
    else if (this.drag.kind === "slider") this.endDrag()
  }

  handleKeyDown(event) {
    if (this.type === "predict" && event.target.closest("[data-confidence-slider]")) {
      const slider = event.target.closest("[data-confidence-slider]")
      const keys = { ArrowLeft: -5, ArrowDown: -5, ArrowRight: 5, ArrowUp: 5 }
      if (event.key in keys) { event.preventDefault(); this.setConfidence(this.confidence + keys[event.key]) }
      else if (event.key === "Home") { event.preventDefault(); this.setConfidence(0) }
      else if (event.key === "End") { event.preventDefault(); this.setConfidence(100) }
    } else if (this.type === "sort" && (event.key === "Enter" || event.key === " ")) {
      const bucket = event.target.closest("[data-bucket]")
      if (bucket) {
        const selected = this.element.querySelector("[data-pool] [data-item].is-selected")
        if (selected) { event.preventDefault(); this.drop(selected, bucket) }
      }
    }
  }

  // Key idea: tap each hidden word, then the takeaway appears.
  masks() { return [...this.element.querySelectorAll("[data-mask]")] }

  revealMask(mask) {
    mask.classList.add("is-revealed")
    mask.setAttribute("aria-pressed", "true")
    this.award(5, mask)
    this.burst(mask, 10)
    if (this.masks().every(item => item.classList.contains("is-revealed"))) {
      this.show(this.element.querySelector("[data-after]"))
      this.win()
    }
  }

  // You're the judge: drag or vote on the top card.
  topCard() { return this.element.querySelector("[data-deck] [data-card]") }

  judge(card, vote) {
    if (!card || !vote) return
    const correct = card.dataset.answer === vote
    this.judgeDone += 1
    if (correct) { this.judgeRight += 1; this.award(5, card); this.burst(card, 12) }
    this.feedback(correct, card.dataset.why)
    this.updateScore(this.judgeRight, this.judgeTotal)
    card.style.transform = `translateX(${vote === "yes" ? 480 : -480}px) rotate(${vote === "yes" ? 24 : -24}deg)`
    card.style.opacity = "0"
    this.later(() => {
      card.remove()
      if (this.judgeDone === this.judgeTotal) {
        this.hide("[data-actions]")
        if (this.judgeRight === this.judgeTotal) this.win()
      }
    }, this.calm ? 0 : 320)
  }

  startJudge(event, card) {
    this.drag = { kind: "judge", card, startX: event.clientX, dx: 0 }
    card.classList.add("is-dragging")
    card.setPointerCapture?.(event.pointerId)
    this.stamp(card, "yes", "✓")
    this.stamp(card, "no", "✗")
    this.startDocumentMove()
  }

  moveJudge(event) {
    const { card, startX } = this.drag
    const dx = event.clientX - startX
    this.drag.dx = dx
    card.style.transform = `translateX(${dx}px) rotate(${dx / 14}deg)`
    card.querySelector(".lw-stamp--yes").style.opacity = Math.max(0, dx / 100)
    card.querySelector(".lw-stamp--no").style.opacity = Math.max(0, -dx / 100)
  }

  endJudge(event) {
    const { card } = this.drag
    const dx = event.clientX - (this.drag.startX || event.clientX)
    this.endDrag()
    card.classList.remove("is-dragging")
    card.querySelectorAll(".lw-stamp").forEach(stamp => stamp.remove())
    if (Math.abs(dx) > 80) this.judge(card, dx > 0 ? "yes" : "no")
    else { card.style.transform = ""; card.style.opacity = "" }
  }

  stamp(card, tone, text) {
    const stamp = document.createElement("span")
    stamp.className = `lw-stamp lw-stamp--${tone}`
    stamp.textContent = text
    card.append(stamp)
  }

  // Sort it: drag a chip into a bucket, or tap a chip then a bucket.
  selectChip(chip) {
    const selected = chip.classList.contains("is-selected")
    this.element.querySelectorAll("[data-pool] [data-item]").forEach(item => {
      item.classList.remove("is-selected")
      item.setAttribute("aria-pressed", "false")
    })
    if (!selected) { chip.classList.add("is-selected"); chip.setAttribute("aria-pressed", "true") }
  }

  drop(chip, bucket) {
    const correct = chip.dataset.item === bucket.dataset.bucket
    chip.classList.remove("is-selected")
    chip.setAttribute("aria-pressed", "false")
    if (correct) {
      chip.classList.remove("is-wrong")
      chip.classList.add("is-right")
      bucket.querySelector("[data-bucket-items]")?.append(chip)
      this.sortRight += 1
      this.award(5, bucket)
      this.burst(bucket, 12)
      this.feedback(true)
      this.updateScore(this.sortRight, this.sortTotal)
      if (this.sortRight === this.sortTotal) this.win()
    } else {
      chip.classList.add("is-wrong")
      this.later(() => chip.classList.remove("is-wrong"), 500)
      this.feedback(false)
    }
  }

  startSort(event, chip) {
    const startX = event.clientX
    const startY = event.clientY
    this.drag = { kind: "sort", chip, startX, startY, ghost: null, bucket: null }
    this.startDocumentMove()
  }

  moveSort(event) {
    const drag = this.drag
    if (!drag.ghost && Math.hypot(event.clientX - drag.startX, event.clientY - drag.startY) < 6) return
    if (!drag.ghost) {
      drag.ghost = drag.chip.cloneNode(true)
      drag.ghost.className = "lw-chip lw-chip--ghost"
      drag.ghost.removeAttribute("data-controller")
      document.body.append(drag.ghost)
      drag.chip.classList.add("is-placeholder")
    }
    drag.ghost.style.left = `${event.clientX - drag.ghost.offsetWidth / 2}px`
    drag.ghost.style.top = `${event.clientY - 20}px`
    const bucket = document.elementFromPoint(event.clientX, event.clientY)?.closest("[data-bucket]")
    if (bucket !== drag.bucket) {
      drag.bucket?.classList.remove("is-over")
      drag.bucket = bucket
      drag.bucket?.classList.add("is-over")
    }
  }

  endSort(event) {
    const drag = this.drag
    const moved = Boolean(drag.ghost)
    const bucket = drag.bucket
    drag.ghost?.remove()
    drag.chip.classList.remove("is-placeholder")
    bucket?.classList.remove("is-over")
    this.suppressClick = moved
    this.endDrag()
    if (moved && bucket) this.drop(drag.chip, bucket)
  }

  // Worked example: play the exchange, then tap the highlighted parts.
  playSteps() {
    this.hide("[data-play]")
    this.show("[data-typing]")
    this.later(() => {
      this.hide("[data-typing]")
      this.show("[data-reply]")
    }, this.calm ? 0 : 900)
  }

  revealHot(hot) {
    hot.classList.add("is-seen")
    this.show(this.element.querySelector(`[data-note="${hot.dataset.hot}"]`))
    this.stepsSeen += 1
    this.award(5, hot)
    this.burst(hot, 10)
    this.updateScore(this.stepsSeen, this.stepsTotal)
    if (this.element.querySelectorAll("[data-hot].is-seen").length === this.element.querySelectorAll("[data-hot]").length) {
      this.show("[data-last]")
    }
  }

  revealLast() {
    this.hide("[data-last]")
    const notes = this.element.querySelectorAll("[data-note]")
    const last = notes[notes.length - 1]
    if (last && last.hidden) { this.show(last); this.stepsSeen += 1; this.award(5, last) }
    this.updateScore(this.stepsSeen, this.stepsTotal)
    if (this.stepsSeen >= this.stepsTotal) this.win()
  }

  // Predict or quick check: one answer, then the explanation and poll bars.
  answer(option) {
    const correct = option.dataset.correct === "true"
    this.element.classList.add("is-answered")
    this.element.querySelectorAll("[data-option]").forEach(item => {
      item.disabled = true
      if (item.dataset.correct === "true") item.classList.add("is-correct")
      if (item.dataset.pct) item.style.setProperty("--pct", item.dataset.pct)
    })
    option.classList.add(correct ? "is-correct" : "is-wrong")
    const reveal = this.element.querySelector("[data-reveal]")
    if (reveal) {
      this.show(reveal)
      const verdict = reveal.querySelector("[data-verdict]")
      if (verdict) verdict.textContent = correct ? this.correctLabel : this.incorrectLabel
    }
    this.dispatch("answer", { correct })
    if (correct) {
      this.award(10, option)
      this.burst(option, 22)
      this.win()
    }
  }

  setConfidence(value) {
    this.confidence = Math.max(0, Math.min(100, Math.round(value)))
    const slider = this.element.querySelector("[data-confidence-slider]")
    if (!slider) return
    slider.setAttribute("aria-valuenow", String(this.confidence))
    const fill = this.element.querySelector("[data-confidence-fill]")
    if (fill) fill.style.width = `${this.confidence}%`
    const label = this.element.querySelector("[data-confidence-label]")
    if (label) label.textContent = `${this.confidence}%`
  }

  startSlider(event) {
    this.drag = { kind: "slider", slider: event.target.closest("[data-confidence-slider]") }
    this.slide(event)
    this.startDocumentMove()
  }

  slide(event) {
    const slider = this.drag?.slider
    if (!slider) return
    const rect = slider.getBoundingClientRect()
    this.setConfidence(((event.clientX - rect.left) / rect.width) * 100)
  }

  // Meter: adding tasks raises capability but barely moves understanding.
  setMeter(value) {
    const tasks = [...this.element.querySelectorAll("[data-task]")]
    const count = Math.max(1, Math.min(this.meterMax, value))
    tasks.forEach(task => {
      const on = Number(task.dataset.task) <= count
      task.classList.toggle("is-on", on)
      task.setAttribute("aria-pressed", String(on))
    })
    const gauges = [...this.element.querySelectorAll("[data-gauge]")]
    gauges.find(gauge => gauge.dataset.gauge === "capability")?.style.setProperty("--value", String(count * 25))
    gauges.find(gauge => gauge.dataset.gauge === "understanding")?.style.setProperty("--value", "4")
    this.meterValue = count
    if (count === this.meterMax && !this.element.classList.contains("is-won")) this.win()
  }

  // Match the pairs: tap one per side and draw a line between them.
  createLines() {
    const grid = this.element.querySelector("[data-match]")
    if (!grid || grid.querySelector(".lw-lines")) return
    const svg = document.createElementNS("http://www.w3.org/2000/svg", "svg")
    svg.setAttribute("class", "lw-lines")
    svg.setAttribute("aria-hidden", "true")
    grid.prepend(svg)
  }

  selectLeft(left) {
    this.element.querySelectorAll("[data-left]").forEach(item => {
      item.classList.remove("is-selected")
      item.setAttribute("aria-pressed", "false")
    })
    left.classList.add("is-selected")
    left.setAttribute("aria-pressed", "true")
  }

  match(right) {
    const left = this.element.querySelector("[data-left].is-selected")
    if (!left) { this.flash(right); return }
    if (left.dataset.left === right.dataset.right) {
      left.classList.remove("is-selected")
      left.setAttribute("aria-pressed", "false")
      left.classList.add("is-done")
      right.classList.add("is-done")
      this.matchPairs.push([left, right])
      this.award(5, right)
      this.burst(right, 12)
      this.updateScore(this.matchPairs.length, this.matchTotal)
      this.drawLines()
      if (this.matchPairs.length === this.matchTotal) this.win()
    } else {
      this.flash(left)
      this.flash(right)
    }
  }

  drawLines() {
    const grid = this.element.querySelector("[data-match]")
    const svg = grid?.querySelector(".lw-lines")
    if (!grid || !svg) return
    const box = grid.getBoundingClientRect()
    svg.setAttribute("viewBox", `0 0 ${box.width} ${box.height}`)
    svg.replaceChildren(...this.matchPairs.map(([left, right]) => {
      const a = left.getBoundingClientRect()
      const b = right.getBoundingClientRect()
      const x1 = a.right - box.left
      const y1 = a.top + a.height / 2 - box.top
      const x2 = b.left - box.left
      const y2 = b.top + b.height / 2 - box.top
      const path = document.createElementNS("http://www.w3.org/2000/svg", "path")
      path.setAttribute("d", `M${x1},${y1} C${x1 + 24},${y1} ${x2 - 24},${y2} ${x2},${y2}`)
      return path
    }))
  }

  showStreak(streak) {
    if (this.type !== "check") return
    const badge = this.element.querySelector("[data-streak]")
    if (!badge) return
    badge.hidden = streak < 2
    if (streak >= 2) badge.textContent = `🔥 ${streak}`
  }

  // Shared feedback, score, reward and motion.
  feedback(correct, why = "") {
    const node = this.element.querySelector("[data-feedback]")
    if (!node) return
    const text = `${correct ? this.correctLabel : this.incorrectLabel}${why ? ` ${why}` : ""}`
    node.textContent = text
  }

  updateScore(done, total) {
    const node = this.element.querySelector("[data-score]")
    if (!node) return
    node.textContent = `${done}/${total}`
    node.classList.remove("is-bumped")
    void node.offsetWidth
    node.classList.add("is-bumped")
  }

  award(amount, node) {
    this.dispatch("xp", { amount, node })
  }

  dispatch(name, detail) {
    this.element.dispatchEvent(new CustomEvent(`lesson-widget:${name}`, { bubbles: true, detail }))
  }

  win() {
    if (this.element.classList.contains("is-won")) return
    this.element.classList.add("is-won")
    this.burst(this.element, 30)
    this.award(20, this.element)
  }

  burst(node, count = 16) {
    if (this.calm) return
    const rect = node.getBoundingClientRect()
    const colors = ["#c9f431", "#ff3d7f", "#4f8cff", "#ffb020", "#8b5cf6"]
    for (let index = 0; index < count; index += 1) {
      const particle = document.createElement("i")
      const angle = Math.random() * Math.PI * 2
      const distance = 36 + Math.random() * 64
      particle.className = "lw-burst"
      particle.style.left = `${rect.left + rect.width / 2}px`
      particle.style.top = `${rect.top + rect.height / 2}px`
      particle.style.background = colors[index % colors.length]
      particle.style.setProperty("--dx", `${Math.cos(angle) * distance}px`)
      particle.style.setProperty("--dy", `${Math.sin(angle) * distance}px`)
      document.body.append(particle)
      this.later(() => particle.remove(), 750)
    }
  }

  flash(node) {
    node.classList.remove("is-wrong")
    void node.offsetWidth
    node.classList.add("is-wrong")
    this.later(() => node.classList.remove("is-wrong"), 500)
  }

  show(target) {
    if (typeof target === "string") this.element.querySelectorAll(target).forEach(node => { node.hidden = false })
    else if (target) target.hidden = false
  }

  hide(selector) {
    this.element.querySelectorAll(selector).forEach(node => { node.hidden = true })
  }

  startDocumentMove() {
    document.addEventListener("pointermove", this.onPointerMove)
    document.addEventListener("pointerup", this.onPointerUp)
  }

  endDrag() {
    document.removeEventListener("pointermove", this.onPointerMove)
    document.removeEventListener("pointerup", this.onPointerUp)
    this.drag = null
  }

  later(callback, delay) {
    const id = setTimeout(callback, delay)
    this.timers.push(id)
    return id
  }
}
