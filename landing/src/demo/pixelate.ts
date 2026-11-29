// StareCore's PixelateEffect, in screen points: how the blur mark redacts what
// is under it. Blocks are half the mark's smaller side, and each block takes
// its colour from a window of half a block that moves inside its cell by a
// seeded pseudo-random amount, so the colours are not cell means on a
// guessable grid.
import type { Point } from './model'

/** StareCore's 8 px floor, on a 2x display. */
export const MINIMUM_BLOCK = 4

export interface Rect {
  x: number
  y: number
  width: number
  height: number
}

export interface PixelCell extends Rect {
  /** The square the block's colour is averaged from. */
  sample: { x: number; y: number; size: number }
}

/** Half the mark's smaller side, floored at MINIMUM_BLOCK. */
export function pixelateBlockSize(width: number, height: number): number {
  const content = Math.min(Math.abs(width), Math.abs(height))
  if (!Number.isFinite(content) || content < 1) return MINIMUM_BLOCK
  return Math.max(Math.ceil(content / 2), MINIMUM_BLOCK)
}

/** A small, fast PRNG step (mulberry32): the same seed gives the same run. */
function random(state: { s: number }): number {
  state.s = (state.s + 0x6d2b79f5) | 0
  let t = state.s
  t = Math.imul(t ^ (t >>> 15), t | 1)
  t ^= t + Math.imul(t ^ (t >>> 7), t | 61)
  return ((t ^ (t >>> 14)) >>> 0) / 4294967296
}

/** The blocks that tile `rect`, each with its seeded sample window. */
export function pixelateCells(rect: Rect, seed: number): PixelCell[] {
  const block = pixelateBlockSize(rect.width, rect.height)
  const cells: PixelCell[] = []
  for (let row = 0, y = 0; y < rect.height; row++, y += block) {
    const height = Math.min(block, rect.height - y)
    for (let column = 0, x = 0; x < rect.width; column++, x += block) {
      const width = Math.min(block, rect.width - x)
      const size = Math.max(1, Math.min(width, height) / 2)
      const state = { s: (seed ^ Math.imul(column + 1, 0x9e3779b1) ^ Math.imul(row + 1, 0x85ebca6b)) | 0 }
      cells.push({
        x: rect.x + x,
        y: rect.y + y,
        width,
        height,
        sample: {
          x: rect.x + x + random(state) * Math.max(0, width - size),
          y: rect.y + y + random(state) * Math.max(0, height - size),
          size,
        },
      })
    }
  }
  return cells
}

/** A stable seed for a mark, so redraws keep its blocks where they were. */
export function markSeed(mark: { points: readonly Point[] }): number {
  let hash = 0x235a7b10
  for (const { x, y } of mark.points) {
    hash = Math.imul(hash ^ Math.round(x * 100), 0x01000193)
    hash = Math.imul(hash ^ Math.round(y * 100), 0x01000193)
  }
  return hash | 0
}

/** The mean colour of RGBA bytes, as a CSS colour. */
export function averageColor(data: Uint8ClampedArray): string {
  const sum = [0, 0, 0, 0]
  for (let i = 0; i < data.length; i += 4) for (let c = 0; c < 4; c++) sum[c] += data[i + c]
  const n = Math.max(1, data.length / 4)
  const [r, g, b, a] = sum.map((v) => Math.round(v / n))
  return `rgba(${r}, ${g}, ${b}, ${Math.round((a / 255) * 100) / 100})`
}
