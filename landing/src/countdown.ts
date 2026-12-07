// The countdown to the first release: what is left, and the moment itself in
// words. Pure, so the prerender (Pacific time) and the browser (the visitor's
// own zone) say the same thing the same way.

export type TimeLeft = { days: number; hours: number; minutes: number; seconds: number }

/** What is left until `target`, or null once it has come. A partial second counts as one. */
export function timeLeft(target: Date, now: Date): TimeLeft | null {
  const remaining = Math.ceil((target.getTime() - now.getTime()) / 1000)
  if (remaining <= 0) return null
  return {
    days: Math.floor(remaining / 86_400),
    hours: Math.floor((remaining % 86_400) / 3_600),
    minutes: Math.floor((remaining % 3_600) / 60),
    seconds: remaining % 60,
  }
}

/** "Tuesday, December 15 at 9:00 AM PST", in `timeZone` (the visitor's when omitted). */
export function releaseLabel(target: Date, timeZone?: string): string {
  const day = new Intl.DateTimeFormat('en-US', { weekday: 'long', month: 'long', day: 'numeric', timeZone }).format(target)
  const time = new Intl.DateTimeFormat('en-US', { hour: 'numeric', minute: '2-digit', timeZone, timeZoneName: 'short' })
    .format(target)
    // Newer ICU puts a narrow no-break space before AM/PM.
    .replace(/ /g, ' ')
  return `${day} at ${time}`
}
