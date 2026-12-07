import { describe, expect, it } from 'vitest'
import { isReleased, previewLaunched, releaseAt } from './launch'

describe('whether the release is out', () => {
  it('is not before 15 December 9:00 PST, and is from that moment on', () => {
    expect(isReleased(new Date('2026-12-15T16:59:59Z'))).toBe(false)
    expect(isReleased(releaseAt)).toBe(true)
    expect(isReleased(new Date('2027-01-01T00:00:00Z'))).toBe(true)
  })

  it('follows the real clock unless the launched preview is on', () => {
    expect(previewLaunched).toBe(false)
  })
})
