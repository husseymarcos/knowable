export function mountCommandSearch() {
  const dialog = document.querySelector("#command-menu")
  if (!dialog) return { destroy() {} }
  const input = dialog.querySelector("#command-input")
  const results = dialog.querySelector("#command-results")
  const status = dialog.querySelector("#command-status")
  const lifetime = new AbortController()
  const { signal } = lifetime
  let request
  let timer
  let version = 0
  let links = []
  let selected = 0
  let returnFocus

  function select(index = 0, scroll = false) {
    selected = index
    links.forEach((link, i) => link.setAttribute("aria-selected", String(i === selected)))
    if (links[selected]) {
      input.setAttribute("aria-activedescendant", links[selected].id)
      if (scroll) links[selected].scrollIntoView({ block: "nearest" })
    } else input.removeAttribute("aria-activedescendant")
  }

  function cancel() {
    clearTimeout(timer)
    request?.abort()
    version++
  }

  async function search() {
    const currentVersion = version
    request = new AbortController()
    try {
      const url = new URL(dialog.dataset.searchUrl, window.location.origin)
      url.searchParams.set("q", input.value.trim())
      const response = await fetch(url, { signal: request.signal, headers: { Accept: "text/html" }, cache: "no-store" })
      if (!response.ok || response.redirected) throw new Error("Search unavailable")
      const html = await response.text()
      if (currentVersion !== version || !dialog.open) return
      results.innerHTML = html
      results.scrollTop = 0
      links = Array.from(results.querySelectorAll(".command-result"))
      links.forEach((link, index) => link.id = `command-option-${index}`)
      select()
      status.textContent = `${links.length} result${links.length === 1 ? "" : "s"}`
    } catch (error) {
      if (error.name === "AbortError" || currentVersion !== version) return
      results.replaceChildren()
      status.textContent = "Search is unavailable. Type again to retry."
    } finally {
      if (currentVersion === version) {
        results.inert = false
        results.removeAttribute("aria-busy")
      }
    }
  }

  function queueSearch(delay = 160) {
    cancel()
    links = []
    select()
    results.inert = true
    results.setAttribute("aria-busy", "true")
    status.textContent = "Searching…"
    timer = setTimeout(search, delay)
  }

  function open() {
    if (dialog.open) return dialog.close()
    returnFocus = document.activeElement
    input.value = ""
    dialog.showModal()
    input.focus()
    queueSearch(0)
  }

  document.querySelector("#search")?.addEventListener("click", open, { signal })
  document.querySelector("#sidebar-search-icon")?.addEventListener("click", open, { signal })
  dialog.querySelector("#command-close").addEventListener("click", () => dialog.close(), { signal })
  dialog.addEventListener("click", event => {
    if (event.target === dialog) {
      const rect = dialog.getBoundingClientRect()
      if (event.clientX < rect.left || event.clientX > rect.right || event.clientY < rect.top || event.clientY > rect.bottom) dialog.close()
    }
    if (event.target.closest(".command-result")) dialog.close()
  }, { signal })
  results.addEventListener("pointermove", event => {
    const index = links.indexOf(event.target.closest(".command-result"))
    if (index >= 0) select(index)
  }, { signal })
  input.addEventListener("input", () => { if (!input.composing) queueSearch() }, { signal })
  input.addEventListener("compositionstart", () => { input.composing = true; cancel() }, { signal })
  input.addEventListener("compositionend", () => { input.composing = false; queueSearch() }, { signal })
  input.addEventListener("keydown", event => {
    if (event.isComposing) return
    if (["ArrowDown", "ArrowUp"].includes(event.key)) {
      event.preventDefault()
      if (links.length) select((selected + (event.key === "ArrowDown" ? 1 : -1) + links.length) % links.length, true)
    } else if (event.key === "Enter") {
      event.preventDefault()
      links[selected]?.click()
    }
  }, { signal })
  document.addEventListener("keydown", event => {
    if ((event.metaKey || event.ctrlKey) && event.key.toLowerCase() === "k") {
      event.preventDefault()
      open()
    }
  }, { signal })
  dialog.addEventListener("close", () => { cancel(); returnFocus?.focus() }, { signal })

  return { destroy() { cancel(); lifetime.abort(); dialog.close() } }
}
