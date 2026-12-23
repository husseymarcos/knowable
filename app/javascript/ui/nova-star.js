// Nova's face on public pages: her eyes follow the pointer, she blinks, and she smiles at the main action.
export const calm = () => matchMedia("(prefers-reduced-motion: reduce)").matches

export function mood(star, name) {
  star.classList.toggle("is-happy", name === "happy")
  star.classList.toggle("is-worried", name === "worried")
}

export function mountNovaStars(root) {
  if (!root.querySelector("[data-nova-star]")) return { destroy() {} }
  const lifetime = new AbortController()
  const { signal } = lifetime
  const stars = () => root.querySelectorAll("[data-nova-star]")
  let pointer = null
  let frame = 0
  const look = () => {
    frame = 0
    stars().forEach(star => {
      const box = star.getBoundingClientRect()
      if (!box.width || box.bottom < 0 || box.top > innerHeight) return
      const x = pointer.x - (box.left + box.width / 2)
      const y = pointer.y - (box.top + box.height / 2)
      const distance = Math.hypot(x, y) || 1
      const reach = Math.min(1, distance / box.width) * box.width
      star.style.setProperty("--look-x", `${x / distance * reach * 0.05}px`)
      star.style.setProperty("--look-y", `${y / distance * reach * 0.07}px`)
    })
  }
  if (!calm()) {
    root.addEventListener("pointermove", event => {
      pointer = { x: event.clientX, y: event.clientY }
      frame ||= requestAnimationFrame(look)
    }, { signal })
  }
  let open = 0
  const blink = setInterval(() => {
    if (calm() || document.hidden) return
    stars().forEach(star => star.classList.add("is-blinking"))
    open = setTimeout(() => stars().forEach(star => star.classList.remove("is-blinking")), 130)
  }, 4200)
  root.querySelectorAll("[data-cheer]").forEach(action => {
    const star = action.closest("section").querySelector("[data-nova-star]")
    action.addEventListener("pointerenter", () => mood(star, "happy"), { signal })
    action.addEventListener("pointerleave", () => mood(star), { signal })
  })
  return {
    destroy() {
      clearInterval(blink)
      clearTimeout(open)
      cancelAnimationFrame(frame)
      lifetime.abort()
    }
  }
}
