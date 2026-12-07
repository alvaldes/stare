import { describe, expect, it } from 'vitest'
import {
  ALIGNMENTS,
  BACKDROP_GRADIENTS,
  BACKDROP_RATIOS,
  backdropLayout,
  canvasSize,
  meshBackground,
  ratioAspect,
} from './backdrop'

describe('the backdrop ratio, as CaptureBackdropRatio answers it', () => {
  it('offers Auto and the seven fixed shapes, in the app order', () => {
    expect(BACKDROP_RATIOS).toEqual(['auto', '1:1', '4:3', '3:2', '16:10', '16:9', '3:4', '9:16'])
  })

  it('follows the capture under Auto, held between 1:3 and 3:1', () => {
    expect(ratioAspect('auto', { width: 640, height: 400 })).toBeCloseTo(1.6)
    expect(ratioAspect('auto', { width: 4000, height: 20 })).toBe(3)
    expect(ratioAspect('auto', { width: 20, height: 4000 })).toBeCloseTo(1 / 3)
    expect(ratioAspect('auto', { width: 0, height: 10 })).toBe(1)
    expect(ratioAspect('16:9', { width: 640, height: 400 })).toBeCloseTo(16 / 9)
  })
})

describe('the canvas, as CaptureBackdrop.canvasSize builds it', () => {
  it('is the capture exactly with no padding under Auto', () => {
    expect(canvasSize({ width: 640, height: 400 }, 0, 'auto')).toEqual({ width: 640, height: 400 })
  })

  it('keeps its shape when the padding grows', () => {
    const small = canvasSize({ width: 640, height: 400 }, 32, '16:9')
    const large = canvasSize({ width: 640, height: 400 }, 96, '16:9')
    expect(small.width / small.height).toBeCloseTo(16 / 9, 2)
    expect(large.width / large.height).toBeCloseTo(16 / 9, 2)
    expect(large.width).toBeGreaterThan(small.width)
  })

  it('always holds the capture plus the margin on every side, in whole pixels', () => {
    const size = canvasSize({ width: 640, height: 400 }, 64, '9:16')
    expect(size.width).toBe(768)
    expect(size.height).toBe(Math.ceil(768 / (9 / 16)))
  })
})

describe('the layout the preview draws', () => {
  it('centres the capture by default and places the slack by the 3×3 grid', () => {
    expect(ALIGNMENTS).toHaveLength(9)
    const capture = { width: 640, height: 400 }
    const centred = backdropLayout(capture, 64, '9:16', 'center')
    const top = backdropLayout(capture, 64, '9:16', 'top')
    const bottom = backdropLayout(capture, 64, '9:16', 'bottom')
    expect(centred.width).toBeCloseTo(640 / 768)
    expect(top.y).toBeCloseTo(64 / centred.canvas.height)
    expect(bottom.y + bottom.height).toBeCloseTo(1 - 64 / centred.canvas.height)
    expect(centred.y).toBeCloseTo((top.y + bottom.y) / 2)
    // A frame with no slack sideways leaves left, centre and right the same.
    expect(backdropLayout(capture, 64, '9:16', 'leading').x).toBeCloseTo(centred.x)
  })
})

describe('the rich gradients, painted like drawMesh', () => {
  it('come from the app library', () => {
    expect(BACKDROP_GRADIENTS.length).toBeGreaterThanOrEqual(6)
    expect(BACKDROP_GRADIENTS[0]).toMatchObject({ start: '#FF5F6D', end: '#FFC371' })
  })

  it('lays the blobs over the top-left to bottom-right diagonal, sized by the longer side', () => {
    const css = meshBackground(BACKDROP_GRADIENTS[0])
    expect(css).toContain('radial-gradient(circle calc(70cqmax) at 15% 85%, #C2185BF2, #C2185B00)')
    expect(css.trim().endsWith('linear-gradient(to bottom right, #FF5F6D, #FFC371)')).toBe(true)
    // A swatch of known size takes the reach in pixels.
    expect(meshBackground(BACKDROP_GRADIENTS[0], 36)).toContain('radial-gradient(circle 25px at 15% 85%')
  })
})
