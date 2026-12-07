import { releaseLabel } from '../countdown'
import { site } from '../site'

const release = new Date(site.releaseAt)

/**
 * The release moment in words. The prerender says it in Pacific time; the
 * client rewrites every one into the visitor's own zone (client/countdown.ts).
 */
export function ReleaseDate() {
  return (
    <time datetime={site.releaseAt} data-release-label="">
      {releaseLabel(release, 'America/Los_Angeles')}
    </time>
  )
}

const units = [
  ['days', 'days'],
  ['hours', 'hours'],
  ['minutes', 'min'],
  ['seconds', 'sec'],
] as const

/**
 * The date, then the time left under it. The digits stay hidden until the
 * client fills them in, so the page never shows a stale count; without
 * script it is just the date. The whole block goes once the release is out.
 */
export function Countdown() {
  return (
    <div data-countdown class="mt-8">
      <p class="text-[15px] text-muted">
        Out <ReleaseDate />
      </p>
      {/* Read once as the date above; a count read aloud every second is noise. */}
      <span data-countdown-clock hidden aria-hidden="true" class="mt-3 flex gap-2">
        {units.map(([unit, label]) => (
          <span class="flex min-w-[4.5rem] flex-col items-center rounded-2xl border border-white/80 bg-paper/60 px-3 pt-2.5 pb-2 shadow-glass backdrop-blur-sm">
            <span data-unit={unit} class="text-[26px] leading-none font-bold tracking-tight tabular-nums">
              00
            </span>
            <span class="mt-1.5 text-[12px] text-muted">{label}</span>
          </span>
        ))}
      </span>
    </div>
  )
}
