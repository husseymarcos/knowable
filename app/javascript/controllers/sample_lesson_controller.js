import { Controller } from "@hotwired/stimulus"
import { mountLessonLab } from "ui/lesson-lab"

// A prepared preview: no account, requests, generation, or stored learning evidence.
export default class extends Controller {
  static targets = ["messages", "lab", "complete", "completion"]

  connect() {
    this.beforePrint = () => {
      this.printDetails = [...this.element.querySelectorAll("#lesson details")].map(detail => ({ detail, open: detail.open, group: detail.getAttribute("name") }))
      this.printDetails.forEach(({ detail }) => { detail.removeAttribute("name"); detail.open = true })
    }
    this.afterPrint = () => {
      this.printDetails?.forEach(({ detail, open, group }) => {
        detail.open = open
        if (group) detail.setAttribute("name", group)
      })
      this.printDetails = null
    }
    window.addEventListener("beforeprint", this.beforePrint)
    window.addEventListener("afterprint", this.afterPrint)
    if (this.hasLabTarget) this.lab = mountLessonLab(this.labTarget)
  }

  disconnect() {
    this.lab?.destroy()
    this.afterPrint()
    window.removeEventListener("beforeprint", this.beforePrint)
    window.removeEventListener("afterprint", this.afterPrint)
  }

  answer(event) {
    const { question, answer } = event.currentTarget.dataset
    const article = document.createElement("article")
    article.className = "nova-message"
    const prompt = document.createElement("div")
    prompt.className = "nova-bubble nova-bubble--user"
    prompt.append(Object.assign(document.createElement("p"), { textContent: question }))
    const reply = document.createElement("div")
    reply.className = "nova-reply"
    const avatar = document.createElement("img")
    avatar.className = "nova-reply-avatar"
    avatar.src = this.element.querySelector(".nova-head-avatar")?.src || ""
    avatar.alt = ""
    const bubble = document.createElement("div")
    bubble.className = "nova-bubble nova-bubble--nova"
    bubble.append(Object.assign(document.createElement("p"), { textContent: answer }))
    reply.append(avatar, bubble)
    article.append(prompt, reply)
    this.messagesTarget.append(article)
    this.messagesTarget.closest(".nova-scroll").scrollTop = this.messagesTarget.closest(".nova-scroll").scrollHeight
  }

  complete() {
    this.completeTarget.hidden = true
    this.completionTarget.hidden = false
  }
}
