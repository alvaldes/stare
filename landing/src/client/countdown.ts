// Ticks the release countdown, says the date in the visitor's own time zone,
// and takes the countdown away when the moment comes.
import { releaseLabel, timeLeft, type TimeLeft } from '../countdown'
import { site } from '../site'

const pad = (value: number) => String(value).padStart(2, '0')

/** Rolls a digit slot to `glyph`: the old one leaves upward, the new one comes up from below. */
function roll(slot: HTMLElement, glyph: string): void {
  const current = slot.lastElementChild
  if ((current ? current.textContent : slot.textContent) === glyph) return
  const next = document.createElement('span')
  next.textContent = glyph
  // The first fill replaces the prerendered dash at once; only real changes roll.
  if (!current) {
    slot.replaceChildren(next)
    return
  }
  next.className = 'countdown-glyph-in'
  current.className = 'countdown-glyph-out'
  slot.append(next)
  // Reduced motion shortens the animation to 1 ms, so this still fires.
  current.addEventListener('animationend', () => current.remove(), { once: true })
}

function showUnit(unit: HTMLElement, value: number): void {
  const glyphs = pad(value).split('')
  let slots = [...unit.querySelectorAll<HTMLElement>('.countdown-slot')]
  // Three-digit days would need a third slot; rebuild to the right count.
  if (slots.length !== glyphs.length) {
    unit.replaceChildren(...glyphs.map(() => Object.assign(document.createElement('span'), { className: 'countdown-slot' })))
    slots = [...unit.querySelectorAll<HTMLElement>('.countdown-slot')]
  }
  glyphs.forEach((glyph, i) => roll(slots[i], glyph))
}

export function startCountdown(onEnd: () => void): void {
  const release = new Date(site.releaseAt)
  const local = releaseLabel(release)
  for (const label of document.querySelectorAll('[data-release-label]')) label.textContent = local

  const countdowns = document.querySelectorAll<HTMLElement>('[data-countdown]')
  if (countdowns.length === 0) return

  let counting = false
  const show = (left: TimeLeft) => {
    counting = true
    for (const unit of document.querySelectorAll<HTMLElement>('[data-countdown] [data-unit]')) {
      showUnit(unit, left[unit.dataset.unit as keyof TimeLeft])
    }
  }

  const tick = () => {
    const left = timeLeft(release, new Date())
    if (left) return show(left)
    clearInterval(timer)
    for (const countdown of countdowns) countdown.hidden = true
    // "Out <date>" in the download section, unless a release already replaced it.
    for (const label of document.querySelectorAll('[data-download-version] [data-release-label]')) {
      if (label.parentElement) label.parentElement.textContent = ''
    }
    // A page opened after the moment already looked for the download on load.
    if (counting) onEnd()
  }
  const timer = setInterval(tick, 1000)
  tick()
}
