import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["dialog"]

  connect() {
    if (this.dialogTarget.dataset.dialogAutoOpen === "true") this.dialogTarget.showModal()
  }

  open() {
    this.element.querySelectorAll("[popover]:popover-open").forEach((menu) => menu.hidePopover())
    this.dialogTarget.showModal()
  }

  closePopover() {
    this.element.querySelectorAll("[popover]:popover-open").forEach(menu => menu.hidePopover())
  }

  openReport() {
    document.querySelector("#lesson-report").showModal()
  }

  openShare() {
    document.querySelector("#lesson .lesson-share-dialog").showModal()
  }

  close() {
    this.dialogTarget.close()
  }

  closeOnBackdrop(event) {
    if (event.target === this.dialogTarget) this.close()
  }
}
