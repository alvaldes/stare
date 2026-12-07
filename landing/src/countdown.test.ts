import { describe, expect, it } from 'vitest'
import { site } from './site'
import { releaseLabel, timeLeft } from './countdown'

const release = new Date(site.releaseAt)

describe('the release date', () => {
  it('is Tuesday 15 December 2026 at 9:00 in California', () => {
    expect(release.toISOString()).toBe('2026-12-15T17:00:00.000Z')
    expect(releaseLabel(release, 'America/Los_Angeles')).toBe('Tuesday, December 15 at 9:00 AM PST')
  })

  it('reads in the visitor’s own time zone', () => {
    expect(releaseLabel(release, 'America/Argentina/Buenos_Aires')).toBe('Tuesday, December 15 at 2:00 PM GMT-3')
    expect(releaseLabel(release, 'Asia/Tokyo')).toBe('Wednesday, December 16 at 2:00 AM GMT+9')
  })
})

describe('the time left', () => {
  it('splits what is left into days, hours, minutes and seconds', () => {
    const now = new Date('2026-12-07T12:34:56Z')
    expect(timeLeft(release, now)).toEqual({ days: 8, hours: 4, minutes: 25, seconds: 4 })
  })

  it('rounds a partial second up, so the last second still shows 1', () => {
    expect(timeLeft(release, new Date(release.getTime() - 400))).toEqual({ days: 0, hours: 0, minutes: 0, seconds: 1 })
  })

  it('is over at the release moment and after it', () => {
    expect(timeLeft(release, release)).toBeNull()
    expect(timeLeft(release, new Date(release.getTime() + 60_000))).toBeNull()
  })
})
