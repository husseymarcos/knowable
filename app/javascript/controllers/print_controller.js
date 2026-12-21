import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  connect() {
    if (new URL(window.location.href).searchParams.has("print")) {
      document.fonts.ready.then(() => { if (this.element.isConnected) this.print() })
    }
  }

  print() {
    document.querySelectorAll("[popover]:popover-open").forEach((menu) => menu.hidePopover())
    window.print()
  }
}
