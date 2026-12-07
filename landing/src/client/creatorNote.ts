// Plays the creator's note once the demo comes into view: a red ring drawn
// around the URL in the pretend Safari bar, a stroke out to the bubble, then
// the message typed letter by letter. Geometry is measured from the layout,
// so the ink follows the URL at any width.
import { SCREEN_HEIGHT, SCREEN_WIDTH } from '../demo/model'
import { graphemes } from '../demo/text'

/** Where the domain sits in the demo screen's 1200×720 space (see DemoScreen). */
const URL_CENTER = { x: 599.4, y: 60 }
const RING_RADIUS = { x: 44, y: 11 }
const TYPE_MS = 32
/** A beat after these, like someone typing a greeting. */
const PAUSE_AFTER = new Set([',', '.', '👋🏻'])

interface Point {
  x: number
  y: number
}

/**
 * The stroke from the ring's top-right to the bubble, in section coordinates.
 * When the bubble is to the right of the ring (beside the title from 1024px,
 * beside the intro on phones) it sweeps up to the bubble's lower-left
 * corner; above the screen it rises to the bubble's bottom edge, a little to
 * the right of the ring, kept on the bubble.
 */
export function connector(from: Point, note: { left: number; right: number; bottom: number }): string {
  const f = (n: number) => n.toFixed(1)
  if (note.left > from.x) {
    // Bends scale with the distance, so the sweep keeps its shape from a
    // phone, where the bubble is a few dozen pixels off, to a wide desktop.
    const to = { x: note.left + 4, y: note.bottom - 10 }
    const dx = to.x - from.x
    const dy = from.y - to.y
    return `M${f(from.x)} ${f(from.y)}C${f(from.x + dx * 0.2)} ${f(from.y - dy * 0.65)} ${f(to.x - dx * 0.75)} ${f(to.y + dy * 0.3)} ${f(to.x)} ${f(to.y)}`
  }
  const to = { x: Math.min(Math.max(from.x + 40, note.left + 24), note.right - 24), y: note.bottom }
  return `M${f(from.x)} ${f(from.y)}C${f(from.x + 12)} ${f(from.y - 24)} ${f(to.x - 12)} ${f(to.y + 24)} ${f(to.x)} ${f(to.y)}`
}

export function playCreatorNote(): void {
  const section = document.getElementById('try')
  const screen = document.getElementById('demo-screen')
  const svg = document.getElementById('creator-ink')
  const ring = document.getElementById('creator-ring')
  const line = document.getElementById('creator-line')
  const note = document.getElementById('creator-note')
  const text = document.getElementById('creator-text')
  if (!section || !screen || !svg || !ring || !line || !note || !text) return

  const reduced = window.matchMedia('(prefers-reduced-motion: reduce)').matches
  // By grapheme, so the emoji appears whole instead of as broken halves.
  const message = graphemes(text.textContent?.trim() ?? '')

  const layout = () => {
    const origin = section.getBoundingClientRect()
    const s = screen.getBoundingClientRect()
    const scaleX = s.width / SCREEN_WIDTH
    const scaleY = s.height / SCREEN_HEIGHT
    const cx = s.left - origin.left + URL_CENTER.x * scaleX
    const cy = s.top - origin.top + URL_CENTER.y * scaleY
    const rx = RING_RADIUS.x * scaleX
    const ry = RING_RADIUS.y * scaleY * 1.6

    // A hand-drawn ring: slightly more than a full turn, starting top-right.
    const start = -Math.PI / 4
    const turn = Math.PI * 2.18
    const points = Array.from({ length: 41 }, (_, i) => {
      const a = start - (i / 40) * turn
      const wobble = 1 + Math.sin(a * 3) * 0.04
      return `${(cx + Math.cos(a) * rx * wobble).toFixed(1)} ${(cy + Math.sin(a) * ry * wobble).toFixed(1)}`
    })
    ring.setAttribute('d', `M${points.join('L')}`)

    const b = note.getBoundingClientRect()
    const from = { x: cx + Math.cos(start) * rx, y: cy + Math.sin(start) * ry }
    line.setAttribute(
      'd',
      connector(from, { left: b.left - origin.left, right: b.right - origin.left, bottom: b.bottom - origin.top }),
    )
  }

  const typeMessage = () => {
    if (reduced) return
    const caret = document.createElement('span')
    caret.className = 'creator-caret'
    text.append(caret)
    let i = 0
    const tick = () => {
      caret.before(message[i])
      i += 1
      if (i < message.length) setTimeout(tick, TYPE_MS + (PAUSE_AFTER.has(message[i - 1]) ? 220 : 0))
      else setTimeout(() => caret.remove(), 1600)
    }
    setTimeout(tick, 250)
  }

  const play = () => {
    // The note waits hidden (see .js #creator-note in style.css) until now.
    note.dataset.played = ''
    if (reduced) {
      ring.setAttribute('stroke-dashoffset', '0')
      line.setAttribute('stroke-dashoffset', '0')
      return
    }
    // Keep the finished height while typing, so the bubble (and the stroke
    // anchored to its corner) doesn't move as lines fill in. Then empty it
    // before it shows, so it never appears full and retypes.
    text.style.minHeight = `${text.getBoundingClientRect().height}px`
    text.textContent = ''
    note.animate([{ opacity: 0, transform: 'translateY(10px) scale(0.96)' }, { opacity: 1, transform: 'none' }], {
      duration: 420,
      delay: 1250,
      easing: 'cubic-bezier(0.22, 1, 0.36, 1)',
      fill: 'backwards',
    })
    const draw = (el: Element, delay: number, duration: number) =>
      el.animate([{ strokeDashoffset: 1 }, { strokeDashoffset: 0 }], {
        duration,
        delay,
        easing: 'cubic-bezier(0.65, 0, 0.35, 1)',
        fill: 'forwards',
      })
    draw(ring, 0, 650)
    draw(line, 600, 700)
    setTimeout(typeMessage, 1500)
  }

  layout()
  new ResizeObserver(layout).observe(section)

  const observer = new IntersectionObserver(
    (entries) => {
      if (!entries.some((e) => e.isIntersecting)) return
      observer.disconnect()
      layout()
      play()
    },
    { threshold: 0.45 },
  )
  observer.observe(screen)
}
