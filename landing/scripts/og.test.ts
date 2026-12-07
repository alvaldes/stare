import { describe, expect, it } from 'vitest'
import { Resvg } from '@resvg/resvg-js'
import { site } from '../src/site'
import { OG_SIZE, RELEASE_AT, TOUCH_ICON_SIZE, ogReleaseLine, renderOgImage, renderTouchIcon, touchIconSvg } from './og'

describe('og:image', () => {
  it('renders a 1200x630 PNG for link previews', async () => {
    const png = await renderOgImage()

    // PNG signature, then the IHDR chunk carries width and height as big-endian u32.
    expect([...png.subarray(0, 8)]).toEqual([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a])
    const view = new DataView(png.buffer, png.byteOffset, png.byteLength)
    expect(view.getUint32(16)).toBe(OG_SIZE.width)
    expect(view.getUint32(20)).toBe(OG_SIZE.height)
    expect(OG_SIZE).toEqual({ width: 1200, height: 630 })
  })

  it('says when Stare comes out, and that it is out once it is', () => {
    // og.ts runs under plain node and cannot import src/, so it keeps its own copy.
    expect(RELEASE_AT).toBe(site.releaseAt)
    expect(ogReleaseLine(new Date('2026-12-07T12:00:00Z'))).toBe('Out December 15')
    expect(ogReleaseLine(new Date('2026-12-15T17:00:00Z'))).toBe('Out now')
  })
})

describe('apple-touch-icon', () => {
  it('renders the favicon as an opaque 180x180 PNG, so iOS rounds its own corners', async () => {
    const png = await renderTouchIcon()

    const view = new DataView(png.buffer, png.byteOffset, png.byteLength)
    expect([...png.subarray(0, 4)]).toEqual([0x89, 0x50, 0x4e, 0x47])
    expect(view.getUint32(16)).toBe(TOUCH_ICON_SIZE)
    expect(view.getUint32(20)).toBe(TOUCH_ICON_SIZE)
    expect(TOUCH_ICON_SIZE).toBe(180)
    const corner = new Resvg(await touchIconSvg(), { font: { loadSystemFonts: false } }).render().pixels
    expect(corner[3]).toBe(255)
  })
})
