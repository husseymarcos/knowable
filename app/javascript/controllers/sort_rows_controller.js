import { Controller } from "@hotwired/stimulus"

// Sorts rows by the clicked header and slides each one from its old place to its new one.
export default class extends Controller {
  static targets = ["header", "body"]

  sort({ currentTarget }) {
    const header = currentTarget.closest("[data-key]")
    const ascending = header.getAttribute("aria-sort") !== "ascending"
    this.headerTargets.forEach((other) => other.setAttribute("aria-sort", "none"))
    header.setAttribute("aria-sort", ascending ? "ascending" : "descending")

    const rows = [...this.bodyTarget.children]
    const before = new Map(rows.map((row) => [row, row.getBoundingClientRect().top]))
    rows.sort((a, b) => (ascending ? 1 : -1) * this.compare(a.dataset[header.dataset.key], b.dataset[header.dataset.key]))
    this.bodyTarget.append(...rows)
    if (!window.matchMedia("(prefers-reduced-motion: reduce)").matches) this.slide(rows, before)
  }

  compare(a, b) {
    return Number.isNaN(Number(a)) ? a.localeCompare(b) : a - b
  }

  slide(rows, before) {
    rows.forEach((row) => row.getAnimations().forEach((animation) => animation.id === "sort" && animation.cancel()))
    rows.forEach((row) => {
      const distance = before.get(row) - row.getBoundingClientRect().top
      if (!distance) return
      row.animate([{ transform: `translateY(${distance}px)` }, { transform: "none" }], {
        id: "sort", duration: 220, easing: "cubic-bezier(0.2, 0, 0, 1)"
      })
    })
  }
}
