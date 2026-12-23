// Where Nova's two cards go: beside the lesson and level with the line, never over the text.
// The lesson keeps its place when there is room and slides over a little when there isn't.
// On a small screen each card is a bottom sheet instead.
const CARD = 330
const GAP = 20
const SHEET_BELOW = 1080
const ROOM_FOR_BOTH = 270

export const isSheet = width => width < SHEET_BELOW
export const fitsBoth = (width, lesson) => !isSheet(width) && (width - lesson) / 2 >= ROOM_FOR_BOTH

export function placeCards({ width, height, lesson, right, left }) {
  if (isSheet(width)) return { sheet: true, slide: 0 }
  const free = (width - lesson) / 2
  const alone = Boolean(right) !== Boolean(left)
  const distance = alone && free < CARD + GAP + 12 ? Math.max(0, Math.min(CARD + GAP + 12 - free, free - 16)) : 0
  const slide = right ? -distance : distance
  const cardWidth = Math.min(CARD, free + distance - GAP - 12)
  const top = card => Math.max(96, Math.min(card.y, height - card.height - 20))
  return {
    sheet: false,
    slide,
    right: right && { left: (width + lesson) / 2 + slide + GAP, top: top(right), width: cardWidth },
    left: left && { left: (width - lesson) / 2 + slide - GAP - cardWidth, top: top(left), width: cardWidth }
  }
}
