import { mountCommandSearch } from "ui/command-search"

export function mountNavigation() {
  const lifetime = new AbortController()
  const { signal } = lifetime
  const search = mountCommandSearch()
  const more = document.querySelector("#more")
  const menu = document.querySelector("#options")
  function toggleMenu(open) {
    if (!more || !menu) return
    menu.hidden = !open
    more.setAttribute("aria-expanded", String(open))
    if (open) menu.querySelector("a,button")?.focus()
  }

  more?.addEventListener("click", () => toggleMenu(menu.hidden), { signal })
  menu?.addEventListener("click", event => {
    if (event.target.closest("[data-close-menu]")) toggleMenu(false)
  }, { signal })
  menu?.addEventListener("keydown", event => {
    const items = Array.from(menu.querySelectorAll("a,button"))
    if (["ArrowDown", "ArrowUp"].includes(event.key)) {
      event.preventDefault()
      const direction = event.key === "ArrowDown" ? 1 : -1
      items[(items.indexOf(document.activeElement) + direction + items.length) % items.length].focus()
    }
  }, { signal })
  document.addEventListener("keydown", event => {
    if (event.key === "Escape" && menu && more && !menu.hidden) {
      toggleMenu(false)
      more.focus()
    }
  }, { signal })
  document.addEventListener("click", event => {
    if (menu && more && !menu.contains(event.target) && !more.contains(event.target)) toggleMenu(false)
  }, { signal })
  return {
    destroy() {
      // Clear open UI before Turbo clones the page for its restoration cache.
      lifetime.abort()
      search.destroy()
      toggleMenu(false)
    }
  }
}

