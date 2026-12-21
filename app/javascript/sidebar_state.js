(() => {
  // Classic script so the workspace can restore its width before first paint.
  // Interactive shell behavior uses this same storage contract.
  window.KnowableSidebar = (() => {
    const minWidth = 54
    const openWidth = 218
    const collapseThreshold = (minWidth + openWidth) / 2
    const collapsedKey = "knowable.sidebar.collapsed"
    const widthKey = "knowable.sidebar.width"

    function read(storage) {
      try {
        storage ||= window.localStorage
        const savedState = storage.getItem(collapsedKey)
        const value = storage.getItem(widthKey)
        const width = value === null ? Number.NaN : Number(value)
        const collapsed = savedState === null
          ? Number.isFinite(width) && width >= minWidth && width <= collapseThreshold
          : savedState === "true"
        return { collapsed, width: collapsed ? minWidth : openWidth }
      } catch {
        return { collapsed: false, width: openWidth }
      }
    }

    function write(width, collapsed, storage) {
      try {
        storage ||= window.localStorage
        storage.setItem(widthKey, String(width))
        storage.setItem(collapsedKey, String(collapsed))
      } catch { /* Storage is optional. */ }
    }

    function apply(root) {
      const { collapsed, width } = read()
      root.classList.toggle("collapsed", collapsed)
      root.style.setProperty("--sidebar-width", `${width}px`)
      root.style.setProperty("--sidebar-width-collapsed", `${minWidth}px`)
    }

    return { minWidth, openWidth, collapseThreshold, read, write, apply }
  })()

  const sidebarRoot = document.currentScript?.parentElement
  if (sidebarRoot?.id === "app") window.KnowableSidebar.apply(sidebarRoot)
})()
