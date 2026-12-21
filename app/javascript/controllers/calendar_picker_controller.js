import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["trigger", "list", "label", "emoji", "input"]

  connect() {
    this.closeOnOutsideClick = this.closeOnOutsideClick.bind(this)
    document.addEventListener("click", this.closeOnOutsideClick)
  }

  disconnect() {
    document.removeEventListener("click", this.closeOnOutsideClick)
  }

  get options() {
    return Array.from(this.listTarget.querySelectorAll('[role="option"]'))
  }

  get selectedOption() {
    return this.listTarget.querySelector('[role="option"][aria-selected="true"]')
  }

  toggle(event) {
    event.preventDefault()
    if (this.listTarget.hidden) this.open()
    else this.close({ focus: true })
  }

  open() {
    this.listTarget.hidden = false
    this.triggerTarget.setAttribute("aria-expanded", "true")
    this.element.classList.add("is-open")
    ;(this.selectedOption || this.options[0])?.focus()
  }

  close({ focus = false } = {}) {
    this.listTarget.hidden = true
    this.triggerTarget.setAttribute("aria-expanded", "false")
    this.element.classList.remove("is-open")
    if (focus) this.triggerTarget.focus()
  }

  closeOnOutsideClick(event) {
    if (!this.listTarget.hidden && !this.element.contains(event.target)) this.close()
  }

  choose(event) {
    const option = event.target.closest('[role="option"]')
    if (!option) return

    this.options.forEach(candidate => candidate.setAttribute("aria-selected", String(candidate === option)))
    this.labelTarget.textContent = option.dataset.label

    this.emojiTarget.textContent = option.dataset.emoji || ""
    if (option.dataset.color) this.emojiTarget.style.setProperty("--c", `var(--course-hue-${option.dataset.color})`)
    else this.emojiTarget.style.removeProperty("--c")

    if (this.hasInputTarget) {
      this.inputTarget.value = option.dataset.value || ""
      this.inputTarget.dispatchEvent(new Event("change", { bubbles: true }))
    }
    this.dispatch("change", { detail: { value: option.dataset.value || "" } })
    this.close({ focus: true })
  }

  keydown(event) {
    if (this.listTarget.hidden) {
      if (["ArrowDown", "ArrowUp", "Enter", " "].includes(event.key)) {
        event.preventDefault()
        this.open()
      }
      return
    }

    if (event.key === "Escape") {
      event.preventDefault()
      this.close({ focus: true })
      return
    }
    if (event.key === "Tab") {
      this.close()
      return
    }

    const index = this.options.indexOf(document.activeElement)
    const last = this.options.length - 1
    if (event.key === "ArrowDown") {
      event.preventDefault()
      this.options[Math.min(index + 1, last)]?.focus()
    } else if (event.key === "ArrowUp") {
      event.preventDefault()
      this.options[Math.max(index - 1, 0)]?.focus()
    } else if (event.key === "Home") {
      event.preventDefault()
      this.options[0]?.focus()
    } else if (event.key === "End") {
      event.preventDefault()
      this.options[last]?.focus()
    } else if (event.key === "Enter" || event.key === " ") {
      const option = document.activeElement.closest?.('[role="option"]')
      if (option) {
        event.preventDefault()
        this.choose({ target: option })
      }
    }
  }
}
