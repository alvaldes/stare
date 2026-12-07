import { releaseLabel } from '../countdown'
import { isReleased } from '../launch'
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
  ['minutes', 'minutes'],
  ['seconds', 'seconds'],
] as const

/**
 * The date, then the time left in a glass tray of raised tiles; each digit
 * rolls in as it changes. The prerender shows dashes, never a count that is
 * already stale; the client fills the digits in. The block goes once the
 * release is out, and a page rendered after that leaves it out.
 */
export function Countdown() {
  if (isReleased()) return null
  return (
    <div data-countdown class="mt-9 lg:mt-0">
      <p class="text-[15px] font-medium text-graphite">
        <span class="text-muted">Out</span> <ReleaseDate />
      </p>
      {/* Read once as the date above; a count read aloud every second is noise. */}
      <div
        data-countdown-clock
        aria-hidden="true"
        class="mt-3.5 inline-flex gap-1.5 rounded-[26px] border border-white/80 bg-paper/45 p-1.5 shadow-glass backdrop-blur-xl backdrop-saturate-150 sm:gap-2 sm:p-2"
      >
        {units.map(([unit, label]) => (
          <div class="countdown-tile relative flex w-[clamp(4.25rem,17vw,6.75rem)] flex-col lg:w-[6rem] xl:w-[6.5rem] items-center rounded-[20px] pt-3.5 pb-2.5 sm:pt-4 sm:pb-3 lg:pt-3.5 lg:pb-2.5">
            <span
              data-unit={unit}
              class="flex text-[clamp(2.25rem,7.5vw,3.75rem)] leading-none lg:text-[2.875rem] xl:text-[3.125rem] font-extrabold tracking-[-0.045em] text-graphite tabular-nums"
            >
              <span class="countdown-slot">–</span>
              <span class="countdown-slot">–</span>
            </span>
            <span class="mt-2 text-[12px] font-medium text-muted sm:text-[13px]">{label}</span>
          </div>
        ))}
      </div>
    </div>
  )
}
