// "Ask the dot": three live answers in which Nova is the moving part.
import { calm, mood } from "ui/nova-star"

const STEP = 38 // milliseconds per check in the loop race
const GRAVITY = 9.8

export const curve = x => x ** 3 - 3 * x
export const slopeAt = x => 3 * x ** 2 - 3

export function slopeWords(x) {
  const slope = slopeAt(x)
  if (Math.abs(slope) < 0.01) return x < 0 ? "Slope 0. It’s flat here, right at the top of a hill." : "Slope 0. Flat again, at the bottom of a valley."
  const number = Math.abs(slope).toFixed(1)
  if (slope > 0) return `Slope ${number}. If I kept going straight, one step right would take me ${number} up.`
  return `Slope −${number}. If I kept going straight, one step right would take me ${number} down.`
}

export function mountNovaDemos(root) {
  const box = root.querySelector("[data-nova-demos]")
  if (!box) return { destroy() {} }
  const lifetime = new AbortController()
  const { signal } = lifetime
  const demos = Object.fromEntries([...box.querySelectorAll("[data-demo]")].map(panel => [panel.dataset.demo, panel]))
  const running = { loops: loops(demos.loops, signal), forces: forces(demos.forces, signal), slope: slope(demos.slope, signal) }
  const picks = [...box.querySelectorAll("[data-demo-pick]")]
  picks.forEach(pick => pick.addEventListener("click", () => {
    picks.forEach(other => other.setAttribute("aria-pressed", String(other === pick)))
    Object.entries(demos).forEach(([name, panel]) => { panel.hidden = name !== pick.dataset.demoPick })
    running[pick.dataset.demoPick].show()
  }, { signal }))

  // The race waits until someone can see it.
  const observer = new IntersectionObserver(entries => {
    if (!entries.some(entry => entry.isIntersecting)) return
    observer.disconnect()
    running.loops.show()
  }, { threshold: 0.4 })
  observer.observe(demos.loops)
  return {
    destroy() {
      observer.disconnect()
      Object.values(running).forEach(demo => demo.stop?.())
      lifetime.abort()
    }
  }
}

function fill(range) {
  range.style.setProperty("--range-value", (range.value - range.min) / (range.max - range.min))
}

// Two Novas check a list at the same pace: one passes over it once, the other once per name.
function loops(panel, signal) {
  const range = panel.querySelector("[data-loops-range]")
  const says = panel.querySelector("[data-says]")
  const tracks = [...panel.querySelectorAll("[data-race]")]
  const star = panel.closest("[data-nova-demos]").querySelector("[data-nova-star]")
  let frame = 0
  const build = () => {
    const size = Number(range.value)
    panel.querySelector("[data-loops-size]").textContent = size
    fill(range)
    return tracks.map(track => {
      const total = track.dataset.race === "nested" ? size * size : size
      const runner = star.cloneNode(true)
      runner.classList.remove("is-happy", "is-worried", "is-blinking")
      const cells = Array.from({ length: total }, () => document.createElement("i"))
      track.style.setProperty("--n", size)
      track.replaceChildren(...cells, runner)
      return { cells, runner, size, total, at: -1, count: track.parentElement.querySelector("[data-race-count]") }
    })
  }
  const place = (lane, step) => {
    const next = Math.min(step, lane.total - 1)
    for (let i = lane.at + 1; i <= next; i += 1) lane.cells[i].className = "is-checked"
    lane.at = next
    lane.count.textContent = next + 1
    lane.runner.style.transform = `translate(${next % lane.size * 100}%, ${Math.floor(next / lane.size) * 100}%)`
    if (step >= lane.total - 1) mood(lane.runner, "happy")
  }
  const run = () => {
    cancelAnimationFrame(frame)
    const lanes = build()
    const { size } = lanes[0]
    says.textContent = `With ${size} names, one loop makes ${size} checks. A loop inside a loop makes ${size * size}.`
    if (calm()) return lanes.forEach(lane => place(lane, lane.total - 1))
    const start = performance.now()
    const tick = now => {
      const step = Math.max(0, Math.floor((now - start) / STEP))
      lanes.forEach(lane => place(lane, step))
      if (step < size * size - 1) frame = requestAnimationFrame(tick)
    }
    frame = requestAnimationFrame(tick)
  }
  range.addEventListener("input", run, { signal })
  panel.querySelector("[data-loops-run]").addEventListener("click", run, { signal })
  build()
  return { show: run, stop: () => cancelAnimationFrame(frame) }
}

// Nova rests on a table. The two arrows always match, until the table goes.
function forces(panel, signal) {
  const range = panel.querySelector("[data-forces-range]")
  const toggle = panel.querySelector("[data-forces-toggle]")
  const stage = panel.querySelector("[data-forces-stage]")
  const body = panel.querySelector("[data-forces-body]")
  const star = body.querySelector("[data-nova-star]")
  let table = true
  const render = () => {
    const mass = Number(range.value)
    const newtons = Math.round(mass * GRAVITY)
    fill(range)
    panel.querySelector("[data-forces-size]").textContent = `${mass} kg`
    body.style.setProperty("--size", `${84 + mass * 6}px`)
    body.style.setProperty("--force", `${26 + mass * 6}px`)
    panel.querySelectorAll("[data-forces-up], [data-forces-down]").forEach(label => { label.textContent = `${newtons} N` })
    stage.classList.toggle("is-falling", !table)
    toggle.textContent = table ? "Take the table away" : "Put the table back"
    mood(star, table ? undefined : "worried")
    panel.querySelector("[data-says]").textContent = table
      ? `Gravity pulls me down with ${newtons} N. The table pushes back with ${newtons} N, so I stay put.`
      : `Gravity still pulls with ${newtons} N, but nothing pushes back. Down I went.`
  }
  range.addEventListener("input", render, { signal })
  toggle.addEventListener("click", () => {
    table = !table
    render()
  }, { signal })
  render()
  return { show: render }
}

// Nova rides a curve and leans with its tangent. Drag the picture or use the slider.
function slope(panel, signal) {
  const range = panel.querySelector("[data-slope-range]")
  const stage = panel.querySelector("[data-slope-stage]")
  const rider = panel.querySelector("[data-slope-rider]")
  const tangent = panel.querySelector("[data-slope-tangent]")
  const star = rider.querySelector("[data-nova-star]")
  const across = x => 400 + x * 170
  const up = y => 200 - y * 58
  const points = Array.from({ length: 97 }, (_, i) => -2.4 + i * 0.05)
  panel.querySelector("[data-slope-curve]").setAttribute("d", `M${points.map(x => `${across(x)} ${up(curve(x))}`).join("L")}`)
  const render = () => {
    const x = Number(range.value)
    const lean = slopeAt(x)
    const box = stage.getBoundingClientRect()
    fill(range)
    panel.querySelector("[data-slope-size]").textContent = `x = ${x.toFixed(1).replace("-", "−")}`
    const reach = 0.9 / Math.hypot(1, lean / 3)
    Object.entries({ x1: across(x - reach), y1: up(curve(x) - lean * reach), x2: across(x + reach), y2: up(curve(x) + lean * reach) })
      .forEach(([name, value]) => tangent.setAttribute(name, value))
    rider.style.left = `${across(x) / 8}%`
    rider.style.top = `${up(curve(x)) / 4}%`
    const angle = Math.atan2(-lean * 58 * box.height / 400, 170 * box.width / 800) * 180 / Math.PI
    rider.style.setProperty("--lean", `${box.width ? angle : 0}deg`)
    mood(star, Math.abs(lean) < 0.01 ? "happy" : undefined)
    panel.querySelector("[data-says]").textContent = slopeWords(x)
  }
  const drag = event => {
    const box = stage.getBoundingClientRect()
    const x = ((event.clientX - box.left) / box.width * 800 - 400) / 170
    // The two flat spots are easy to miss, so they pull her in a little.
    range.value = Math.abs(Math.abs(x) - 1) < 0.08 ? Math.sign(x) : x
    render()
  }
  stage.addEventListener("pointerdown", event => { stage.setPointerCapture(event.pointerId); drag(event) }, { signal })
  stage.addEventListener("pointermove", event => { if (stage.hasPointerCapture(event.pointerId)) drag(event) }, { signal })
  range.addEventListener("input", render, { signal })
  addEventListener("resize", render, { signal })
  render()
  return { show: render }
}
