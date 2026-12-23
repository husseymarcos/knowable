// Terms the student has already met. Each one is dotted the first time it comes up in a part,
// so a tap can bring its plain-words meaning back.
const SKIP = "a, button, code, pre, h1, h2, h3, th, dt, [data-widget], .nova-term, .lesson-callout--jargon, .lesson-formula"
const patterns = new Map()

function pattern(term) {
  if (!patterns.has(term)) {
    const words = term.replace(/[.*+?^${}()|[\]\\]/g, "\\$&").replace(/\s+/g, "\\s+")
    patterns.set(term, new RegExp(`(?<![\\p{L}\\p{N}])${words}(?:s|es)?(?![\\p{L}\\p{N}])`, "iu"))
  }
  return patterns.get(term)
}

export function findTerm(text, term) {
  const match = pattern(term).exec(text)
  return match && { index: match.index, length: match[0].length }
}

// Only what came before: a term from an earlier part of this lesson, else one from a finished lesson.
export function knownIdeas(ideas, lessonId, section) {
  const known = new Map()
  ideas.forEach(idea => {
    const key = idea.term.toLowerCase()
    if ((idea.lesson_id !== lessonId || idea.section < section) && !known.has(key)) known.set(key, idea)
  })
  return [...known.values()].sort((a, b) => b.term.length - a.term.length)
}

export function markTerms(root, ideas) {
  ideas.forEach(idea => {
    const walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT)
    for (let node = walker.nextNode(); node; node = walker.nextNode()) {
      const skipped = node.parentElement.closest(SKIP)
      if (skipped && skipped !== root && root.contains(skipped)) continue
      const found = findTerm(node.data, idea.term)
      if (!found) continue
      const text = node.splitText(found.index)
      text.splitText(found.length)
      const term = document.createElement("span")
      term.className = "nova-term"
      term.setAttribute("role", "button")
      term.tabIndex = 0
      term.idea = idea
      text.replaceWith(term)
      term.append(text)
      return
    }
  })
}
