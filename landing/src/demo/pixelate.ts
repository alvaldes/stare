// StareCore's PixelateEffect, in screen points: how the blur mark redacts what
// is under it. The look is CleanShot's, measured: blocks of 12 pt (about one
// text cap height) whatever the size of the box, never below 8 px, tiling the
// box from its own top-left corner, each block the mean of its whole cell.

/** PixelateEffect.blockPoints: the block's side in points. */
export const PIXELATE_BLOCK_POINTS = 12
/** PixelateEffect.minimumBlockSize: the smallest block, in pixels. */
export const MINIMUM_BLOCK_PIXELS = 8

export interface Rect {
  x: number
  y: number
  width: number
  height: number
}

/** The block in pixels for a surface of `scale` pixels per point (PixelateEffect.blockSize). */
export function pixelateBlockSize(scale: number): number {
  if (!Number.isFinite(scale) || scale <= 0) return Math.max(PIXELATE_BLOCK_POINTS, MINIMUM_BLOCK_PIXELS)
  return Math.max(Math.ceil(PIXELATE_BLOCK_POINTS * scale), MINIMUM_BLOCK_PIXELS)
}

/** The cells of side `block` that tile `rect` from its top-left corner; the last row and column are clipped. */
export function pixelateCells(rect: Rect, block: number): Rect[] {
  const step = Math.max(block, 1)
  const cells: Rect[] = []
  for (let y = 0; y < rect.height; y += step) {
    for (let x = 0; x < rect.width; x += step) {
      cells.push({ x: rect.x + x, y: rect.y + y, width: Math.min(step, rect.width - x), height: Math.min(step, rect.height - y) })
    }
  }
  return cells
}

/** The mean colour of a cell of an RGBA buffer `width` pixels wide, as a CSS colour. */
export function cellMean(data: Uint8ClampedArray, width: number, cell: Rect): string {
  const sum = [0, 0, 0, 0]
  for (let y = cell.y; y < cell.y + cell.height; y++) {
    for (let x = cell.x; x < cell.x + cell.width; x++) {
      const i = (y * width + x) * 4
      for (let c = 0; c < 4; c++) sum[c] += data[i + c]
    }
  }
  return toColor(sum, cell.width * cell.height)
}

/** The mean colour of RGBA bytes, as a CSS colour. */
export function averageColor(data: Uint8ClampedArray): string {
  const sum = [0, 0, 0, 0]
  for (let i = 0; i < data.length; i += 4) for (let c = 0; c < 4; c++) sum[c] += data[i + c]
  return toColor(sum, data.length / 4)
}

function toColor(sum: number[], count: number): string {
  const n = Math.max(1, count)
  const [r, g, b, a] = sum.map((v) => Math.round(v / n))
  return `rgba(${r}, ${g}, ${b}, ${Math.round((a / 255) * 100) / 100})`
}
