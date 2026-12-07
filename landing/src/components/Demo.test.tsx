import { describe, expect, it } from 'vitest'
import { connector } from '../client/creatorNote'
import { Demo } from './Demo'

const html = (<Demo />).toString()

describe("creator's note", () => {
  it('sits above the pretend Mac at every width, between the intro and the screen', () => {
    const note = html.indexOf('id="creator-note"')
    expect(note).toBeGreaterThan(html.indexOf('id="try-title"'))
    expect(note).toBeLessThan(html.indexOf('id="demo"'))
  })

  it('draws the ring and the stroke at every width, not only beside the title', () => {
    const ink = html.match(/<svg id="creator-ink"[^>]*class="([^"]*)"/)
    expect(ink?.[1]).not.toContain('hidden')
  })
})

describe('creator stroke', () => {
  const ringTop = { x: 200, y: 400 }

  it('runs out to the bubble’s lower-left corner when the bubble sits beside the title', () => {
    const d = connector(ringTop, { left: 700, right: 1140, bottom: 200 })
    expect(d.startsWith('M200.0 400.0C')).toBe(true)
    expect(d.endsWith(' 704.0 190.0')).toBe(true)
  })

  it('rises to the bubble’s bottom edge when the bubble sits above the screen', () => {
    // A phone: the bubble spans the column right above the ring.
    const d = connector(ringTop, { left: 16, right: 359, bottom: 330 })
    expect(d.startsWith('M200.0 400.0C')).toBe(true)
    expect(d.endsWith(' 240.0 330.0')).toBe(true)
  })

  it('keeps the end on the bubble when the ring is past its right edge', () => {
    const d = connector({ x: 500, y: 400 }, { left: 100, right: 440, bottom: 330 })
    expect(d.endsWith(' 416.0 330.0')).toBe(true)
  })
})
