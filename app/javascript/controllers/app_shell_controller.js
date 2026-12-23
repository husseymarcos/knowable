import { Controller } from "@hotwired/stimulus"
import { mountCommandSearch } from "ui/command-search"

export default class extends Controller {
  connect() {
    if (document.documentElement.hasAttribute("data-turbo-preview")) return
    this.search = mountCommandSearch()
    // Clear open UI before Turbo clones the page for its restoration cache.
    this.beforeCache = () => this.destroy()
    document.addEventListener("turbo:before-cache", this.beforeCache)
  }

  disconnect() {
    this.destroy()
    document.removeEventListener("turbo:before-cache", this.beforeCache)
  }

  destroy() {
    this.search?.destroy()
    this.search = null
  }
}
