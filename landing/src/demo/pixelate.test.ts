import { describe, expect, it } from 'vitest'
import { averageColor, cellMean, MINIMUM_BLOCK_PIXELS, PIXELATE_BLOCK_POINTS, pixelateBlockSize, pixelateCells } from './pixelate'

describe('the blur mark pixelates, as StareCore PixelateEffect does', () => {
  it('uses a 12 pt block whatever the box, floored at 8 px', () => {
    expect(PIXELATE_BLOCK_POINTS).toBe(12)
    expect(MINIMUM_BLOCK_PIXELS).toBe(8)
    expect(pixelateBlockSize(2)).toBe(24)
    expect(pixelateBlockSize(1)).toBe(12)
    expect(pixelateBlockSize(1.5)).toBe(18)
    expect(pixelateBlockSize(0.5)).toBe(8)
    expect(pixelateBlockSize(0)).toBe(12)
    expect(pixelateBlockSize(Number.NaN)).toBe(12)
  })

  it('tiles the rectangle from its own top-left corner, with nothing outside it', () => {
    const rect = { x: 10, y: 20, width: 100, height: 45 }
    const cells = pixelateCells(rect, 12)
    expect(cells[0]).toEqual({ x: 10, y: 20, width: 12, height: 12 })
    const area = cells.reduce((sum, c) => sum + c.width * c.height, 0)
    expect(area).toBe(rect.width * rect.height)
    // 100 / 12 → 8 full columns and a 4 pt one; 45 / 12 → 3 full rows and a 9 pt one.
    expect(cells).toHaveLength(9 * 4)
    expect(cells[cells.length - 1]).toEqual({ x: 106, y: 56, width: 4, height: 9 })
    for (const c of cells) {
      expect(c.x + c.width).toBeLessThanOrEqual(rect.x + rect.width)
      expect(c.y + c.height).toBeLessThanOrEqual(rect.y + rect.height)
    }
  })

  it('does not change the block with the size of the box', () => {
    const small = pixelateCells({ x: 0, y: 0, width: 40, height: 20 }, 12)
    const large = pixelateCells({ x: 0, y: 0, width: 400, height: 200 }, 12)
    expect(small[0].width).toBe(large[0].width)
  })

  it('colours each block with the mean of its whole cell', () => {
    // A 4×2 image: left half red, right half blue.
    const data = new Uint8ClampedArray([
      255, 0, 0, 255, 255, 0, 0, 255, 0, 0, 255, 255, 0, 0, 255, 255,
      255, 0, 0, 255, 255, 0, 0, 255, 0, 0, 255, 255, 0, 0, 255, 255,
    ])
    expect(cellMean(data, 4, { x: 0, y: 0, width: 2, height: 2 })).toBe('rgba(255, 0, 0, 1)')
    expect(cellMean(data, 4, { x: 1, y: 0, width: 2, height: 2 })).toBe('rgba(128, 0, 128, 1)')
    expect(cellMean(data, 4, { x: 0, y: 0, width: 4, height: 2 })).toBe('rgba(128, 0, 128, 1)')
  })

  it('averages RGBA pixels into a CSS colour', () => {
    const data = new Uint8ClampedArray([255, 0, 0, 255, 0, 0, 255, 255])
    expect(averageColor(data)).toBe('rgba(128, 0, 128, 1)')
  })
})
