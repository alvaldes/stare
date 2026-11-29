import { describe, expect, it } from 'vitest'
import { averageColor, MINIMUM_BLOCK, markSeed, pixelateBlockSize, pixelateCells } from './pixelate'

describe('the blur mark pixelates, as StareCore PixelateEffect does', () => {
  it('derives the block from half the smaller side, floored at the minimum', () => {
    expect(pixelateBlockSize(100, 40)).toBe(20)
    expect(pixelateBlockSize(41, 300)).toBe(21)
    expect(pixelateBlockSize(6, 200)).toBe(MINIMUM_BLOCK)
    expect(pixelateBlockSize(0, 0)).toBe(MINIMUM_BLOCK)
  })

  it('tiles the whole rectangle with blocks and nothing outside it', () => {
    const rect = { x: 10, y: 20, width: 100, height: 45 }
    const cells = pixelateCells(rect, 7)
    const area = cells.reduce((sum, c) => sum + c.width * c.height, 0)
    expect(area).toBe(rect.width * rect.height)
    for (const c of cells) {
      expect(c.x).toBeGreaterThanOrEqual(rect.x)
      expect(c.y).toBeGreaterThanOrEqual(rect.y)
      expect(c.x + c.width).toBeLessThanOrEqual(rect.x + rect.width)
      expect(c.y + c.height).toBeLessThanOrEqual(rect.y + rect.height)
    }
  })

  it('samples a window of half a block that moves inside its own cell', () => {
    for (const c of pixelateCells({ x: 0, y: 0, width: 120, height: 60 }, 3)) {
      expect(c.sample.size).toBe(Math.max(1, Math.min(c.width, c.height) / 2))
      expect(c.sample.x).toBeGreaterThanOrEqual(c.x)
      expect(c.sample.y).toBeGreaterThanOrEqual(c.y)
      expect(c.sample.x + c.sample.size).toBeLessThanOrEqual(c.x + c.width)
      expect(c.sample.y + c.sample.size).toBeLessThanOrEqual(c.y + c.height)
    }
  })

  it('keeps the same windows for the same mark and moves them for another', () => {
    const rect = { x: 0, y: 0, width: 200, height: 80 }
    const windows = (seed: number) => pixelateCells(rect, seed).map((c) => [c.sample.x, c.sample.y])
    expect(windows(11)).toEqual(windows(11))
    expect(windows(11)).not.toEqual(windows(12))
  })

  it('seeds from the mark, so a redraw never reshuffles its blocks', () => {
    const a = { points: [{ x: 1, y: 2 }, { x: 90, y: 40 }] }
    expect(markSeed(a)).toBe(markSeed({ points: [{ x: 1, y: 2 }, { x: 90, y: 40 }] }))
    expect(markSeed(a)).not.toBe(markSeed({ points: [{ x: 1, y: 2 }, { x: 91, y: 40 }] }))
  })

  it('averages the RGBA pixels of a sample window', () => {
    const data = new Uint8ClampedArray([255, 0, 0, 255, 0, 0, 255, 255])
    expect(averageColor(data)).toBe('rgba(128, 0, 128, 1)')
  })
})
