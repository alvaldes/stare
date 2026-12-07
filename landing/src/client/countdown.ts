// Ticks the release countdown, says the date in the visitor's own time zone,
// and takes the countdown away when the moment comes.
import { releaseLabel, timeLeft, type TimeLeft } from '../countdown'
import { site } from '../site'

const pad = (value: number) => String(value).padStart(2, '0')

export function startCountdown(onEnd: () => void): void {
  const release = new Date(site.releaseAt)
  const local = releaseLabel(release)
  for (const label of document.querySelectorAll('[data-release-label]')) label.textContent = local

  const countdowns = document.querySelectorAll<HTMLElement>('[data-countdown]')
  if (countdowns.length === 0) return

  let counting = false
  const show = (left: TimeLeft) => {
    counting = true
    for (const countdown of countdowns) {
      for (const unit of countdown.querySelectorAll<HTMLElement>('[data-unit]')) {
        unit.textContent = pad(left[unit.dataset.unit as keyof TimeLeft])
      }
      const clock = countdown.querySelector<HTMLElement>('[data-countdown-clock]')
      if (clock) clock.hidden = false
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
