(() => {
  // Classic script so the workspace restores its color theme before first paint.
  // Theme toggles read and write through this same storage contract.
  window.KnowableTheme = (() => {
    const storageKey = "knowable.theme"
    const validThemes = new Set(["light", "dark"])

    function systemTheme() {
      try {
        return window.matchMedia?.("(prefers-color-scheme: dark)")?.matches ? "dark" : "light"
      } catch {
        return "light"
      }
    }

    function read(storage) {
      try {
        storage ||= window.localStorage
        const saved = storage.getItem(storageKey)
        if (validThemes.has(saved)) return saved
      } catch { /* Storage is optional. */ }
      return systemTheme()
    }

    function write(theme, storage) {
      if (!validThemes.has(theme)) return
      try {
        storage ||= window.localStorage
        storage.setItem(storageKey, theme)
      } catch { /* Storage is optional. */ }
    }

    function apply(theme, root) {
      const target = root || document.documentElement
      const resolved = validThemes.has(theme) ? theme : read()
      target.dataset.theme = resolved
      return resolved
    }

    return { storageKey, read, write, apply }
  })()

  window.KnowableTheme.apply()
})()
