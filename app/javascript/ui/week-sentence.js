// The landing's sentence: each blank steps through its options and Nova says whether the course fits.
import { calm, mood } from "ui/nova-star"

const TOPICS = 8
const TOPIC_MINUTES = 15
const OPTIONS = {
  minutes: [["30 minutes", 30], ["45 minutes", 45], ["15 minutes", 15]],
  days: [["3 days", [0, 2, 4]], ["5 days", [0, 1, 2, 3, 4]], ["1 day", [2]], ["2 days", [1, 3]]],
  exam: [["in two weeks", 14], ["in a month", 27], ["in one week", 7]]
}

// Fills the chosen weekdays with topics until the exam. Days count from a Monday.
export function fitTopics({ minutes, days, exam }) {
  const studyDays = []
  let left = TOPICS
  for (let day = 0; day < exam && left > 0; day += 1) {
    if (!days.includes(day % 7)) continue
    left = Math.max(0, left - Math.floor(minutes / TOPIC_MINUTES))
    studyDays.push(day)
  }
  return { studyDays, left, spare: exam - studyDays.at(-1) - 1 }
}

export function weekVerdict({ left, spare }) {
  if (left) return `${TOPICS - left} of ${TOPICS} topics fit. ${left} ${left === 1 ? "does" : "do"} not, so I’d ask for more time.`
  return `All ${TOPICS} topics fit, with ${spare} ${spare === 1 ? "day" : "days"} to spare.`
}

export function mountWeekSentence(root) {
  const lifetime = new AbortController()
  const box = root.querySelector("[data-week-sentence]")
  if (!box) return { destroy() {} }
  const star = box.querySelector("[data-nova-star]")
  const buttons = [...box.querySelectorAll("[data-cycle]")]
  const chosen = { minutes: 0, days: 0, exam: 0 }
  const render = () => {
    buttons.forEach(({ dataset }, i) => { buttons[i].textContent = OPTIONS[dataset.cycle][chosen[dataset.cycle]][0] })
    const [minutes, days, exam] = ["minutes", "days", "exam"].map(key => OPTIONS[key][chosen[key]][1])
    const plan = fitTopics({ minutes, days, exam })
    box.querySelector("[data-week-strip]").replaceChildren(...Array.from({ length: 28 }, (_, day) => {
      const cell = document.createElement("i")
      cell.className = day > exam ? "is-after" : day === exam ? "is-exam" : plan.studyDays.includes(day) ? "is-study" : ""
      return cell
    }))
    box.querySelector("[data-week-result]").textContent = weekVerdict(plan)
    mood(star, plan.left ? "worried" : "happy")
  }
  buttons.forEach(button => button.addEventListener("click", () => {
    const key = button.dataset.cycle
    chosen[key] = (chosen[key] + 1) % OPTIONS[key].length
    render()
    if (!calm()) button.animate([{ transform: "translateY(3px)" }, { transform: "none" }], { duration: 160, easing: "cubic-bezier(0.23, 1, 0.32, 1)" })
  }, { signal: lifetime.signal }))
  render()
  return { destroy: () => lifetime.abort() }
}
