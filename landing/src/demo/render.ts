// Draws the vector model onto a 2D canvas, following StareCore's MarkRenderer.
import { arrowHeadBarbs, normalizedRect, spotlightCornerRadius, spotlightCoversCanvas } from './geometry'
import {
  BADGE_DIAMETER,
  ERASER_RADIUS,
  inkHex,
  isTransient,
  laserOpacity,
  lineWidth,
  type Mark,
  opacity,
  SCREEN_HEIGHT,
  SCREEN_WIDTH,
  SHAPE_FILL_OPACITY,
  SPOTLIGHT_DIM_ALPHA,
  TEXT_SIZE,
} from './model'
import { averageColor, markSeed, pixelateCells } from './pixelate'
import type { DrawingSession } from './session'

/** The system font stack, standing in for the app's NSFont.systemFont. */
export const TEXT_FONT_FAMILY = '-apple-system, BlinkMacSystemFont, "Helvetica Neue", system-ui, sans-serif'

export function textFont(weight = 1): string {
  return `400 ${TEXT_SIZE * weight}px ${TEXT_FONT_FAMILY}`
}

/** Inks light enough that a white step number would disappear on them. */
const LIGHT_INKS = new Set(['white', 'yellow'])

export interface DrawOptions {
  /** Clock for fading lasers, in milliseconds. */
  now?: number
  /** False leaves transient marks out, as a capture does. */
  transient?: boolean
  /**
   * What a blur mark pixelates, laid over the whole surface. Without one the
   * canvas leaves blur marks to the caller (the live demo covers them with CSS,
   * because the page shown on its screen can't be read).
   */
  backdrop?: CanvasImageSource
  /** The surface a spotlight dims, in the marks' points. Defaults to the demo screen. */
  bounds?: { width: number; height: number }
}

export interface Drawable {
  mark: Mark
  badge: number | null
  /** The mark still being dragged: a spotlight previews as a plain outline. */
  inProgress: boolean
}

/**
 * The marks to draw, in the app's order: lasers first so they pass under the
 * other marks, then everything else, then the stroke in progress.
 */
export function drawableMarks(session: DrawingSession, options: DrawOptions = {}): Drawable[] {
  const committed = session.marks.map((mark, index) => ({ mark, badge: session.badgeNumber(index), inProgress: false }))
  const current = session.current ? [{ mark: session.current, badge: nextBadgeNumber(session), inProgress: true }] : []
  const all = [...committed, ...current]
  const lasers = options.transient === false ? [] : all.filter((d) => isTransient(d.mark.tool))
  return [...lasers, ...all.filter((d) => !isTransient(d.mark.tool))]
}

export function drawSession(ctx: CanvasRenderingContext2D, session: DrawingSession, options: DrawOptions = {}): void {
  for (const { mark, badge, inProgress } of drawableMarks(session, options)) {
    drawMark(ctx, mark, badge, options.now, { ...options, inProgress })
  }
}

function nextBadgeNumber(session: DrawingSession): number {
  return session.marks.filter((m) => m.tool === 'number').length + 1
}

/** `now` fades a laser; without it a laser draws at full strength (samples). */
export function drawMark(
  ctx: CanvasRenderingContext2D,
  mark: Mark,
  badge: number | null,
  now?: number,
  surface: DrawOptions & { inProgress?: boolean } = {},
): void {
  if (mark.tool === 'blur') {
    if (surface.backdrop) drawRedaction(ctx, mark, surface.backdrop, surface.bounds)
    return
  }
  if (mark.tool === 'spotlight' && !surface.inProgress) {
    drawSpotlight(ctx, mark, surface.bounds)
    return
  }
  const weight = mark.weight ?? 1
  const width = lineWidth(mark.tool) * weight
  const color = inkHex(mark.ink)
  const [start] = mark.points
  const end = mark.points[mark.points.length - 1]

  ctx.save()
  ctx.globalAlpha = isTransient(mark.tool) && now !== undefined ? laserOpacity(mark, now) : opacity(mark.tool)
  ctx.strokeStyle = color
  ctx.fillStyle = color
  ctx.lineWidth = width
  ctx.lineCap = 'round'
  ctx.lineJoin = 'round'

  switch (mark.tool) {
    case 'pen':
    case 'highlighter':
    case 'laser':
      if (mark.points.length === 1) {
        ctx.beginPath()
        ctx.arc(start.x, start.y, width / 2, 0, Math.PI * 2)
        ctx.fill()
      } else {
        strokeSmooth(ctx, mark)
      }
      break
    case 'line':
      ctx.beginPath()
      ctx.moveTo(start.x, start.y)
      ctx.lineTo(end.x, end.y)
      ctx.stroke()
      break
    case 'arrow': {
      ctx.beginPath()
      ctx.moveTo(start.x, start.y)
      ctx.lineTo(end.x, end.y)
      for (const barb of arrowHeadBarbs(start, end, weight)) {
        ctx.moveTo(end.x, end.y)
        ctx.lineTo(barb.x, barb.y)
      }
      ctx.stroke()
      // A solid head inks the triangle the two barbs span, over the shaft.
      const barbs = arrowHeadBarbs(start, end, weight)
      if (mark.arrowHead === 'filled' && barbs.length === 2) {
        ctx.beginPath()
        ctx.moveTo(end.x, end.y)
        ctx.lineTo(barbs[0].x, barbs[0].y)
        ctx.lineTo(barbs[1].x, barbs[1].y)
        ctx.closePath()
        ctx.fill()
      }
      break
    }
    case 'rectangle': {
      const r = normalizedRect(start, end)
      ctx.beginPath()
      ctx.rect(r.x, r.y, r.width, r.height)
      fillWash(ctx, mark)
      ctx.stroke()
      break
    }
    case 'ellipse': {
      const r = normalizedRect(start, end)
      ctx.beginPath()
      ctx.ellipse(r.x + r.width / 2, r.y + r.height / 2, r.width / 2, r.height / 2, 0, 0, Math.PI * 2)
      fillWash(ctx, mark)
      ctx.stroke()
      break
    }
    case 'spotlight': {
      // A spotlight being dragged previews its own outline, at the shape
      // tools' weight of 3 and with no dim, as the app's preview does.
      const r = normalizedRect(start, end)
      ctx.lineWidth = 3 * weight
      ctx.beginPath()
      ctx.roundRect(r.x, r.y, r.width, r.height, spotlightCornerRadius(r))
      ctx.stroke()
      break
    }
    case 'number':
      drawBadge(ctx, mark, badge ?? 1, weight)
      break
    case 'text':
      ctx.font = textFont(weight)
      ctx.textBaseline = 'top'
      ctx.fillText(mark.text ?? '', start.x, start.y)
      break
    case 'eraser':
      // Only the shortcuts panel draws this: the path the eraser swept.
      ctx.globalAlpha = 0.22
      ctx.strokeStyle = '#5b6275'
      ctx.lineWidth = ERASER_RADIUS * 2 * weight
      ctx.beginPath()
      ctx.moveTo(start.x, start.y)
      ctx.lineTo(end.x, end.y)
      ctx.stroke()
      break
  }
  ctx.restore()
}

/** A filled shape paints its ink wash first; the outline then covers its edge. */
function fillWash(ctx: CanvasRenderingContext2D, mark: Mark): void {
  if (!mark.filled) return
  ctx.save()
  ctx.globalAlpha = SHAPE_FILL_OPACITY
  ctx.fill()
  ctx.restore()
}

const SCREEN_BOUNDS = { width: SCREEN_WIDTH, height: SCREEN_HEIGHT }

/**
 * The spotlight: no ink, a flat dim over the whole surface with the region's
 * rounded rectangle cut out of it, as MarkRenderer.drawFlatSpotlight paints.
 */
function drawSpotlight(ctx: CanvasRenderingContext2D, mark: Mark, bounds = SCREEN_BOUNDS): void {
  const rect = normalizedRect(mark.points[0], mark.points[mark.points.length - 1])
  if (rect.width <= 0 || rect.height <= 0 || spotlightCoversCanvas(rect, bounds)) return

  ctx.save()
  ctx.fillStyle = `rgba(0, 0, 0, ${SPOTLIGHT_DIM_ALPHA})`
  ctx.beginPath()
  ctx.rect(0, 0, bounds.width, bounds.height)
  ctx.roundRect(rect.x, rect.y, rect.width, rect.height, spotlightCornerRadius(rect))
  ctx.fill('evenodd')
  ctx.restore()
}

/** BlurEffect.defaultRadius, in points: the smooth blur and the secure one's softening. */
export const REDACTION_BLUR_RADIUS = 15

/**
 * The blur mark, in its redaction mode (MarkRenderer.redactionPatch): Pixelate,
 * the pixelate softened by a blur (Blur (secure)), a plain blur of the backdrop
 * (Blur (smooth)), or solid black (Black Out).
 */
function drawRedaction(ctx: CanvasRenderingContext2D, mark: Mark, backdrop: CanvasImageSource, bounds = SCREEN_BOUNDS): void {
  const r = normalizedRect(mark.points[0], mark.points[mark.points.length - 1])
  if (r.width <= 0 || r.height <= 0) return
  const mode = mark.redaction ?? 'pixelate'
  if (mode === 'blackOut') {
    ctx.save()
    ctx.fillStyle = '#000000'
    ctx.fillRect(r.x, r.y, r.width, r.height)
    ctx.restore()
    return
  }
  const scale = ctx.getTransform().a || 1
  if (mode === 'smooth') {
    drawBlurred(ctx, r, scale, (padded, pad) => {
      const pctx = padded.getContext('2d')!
      pctx.setTransform(scale, 0, 0, scale, (pad - r.x) * scale, (pad - r.y) * scale)
      pctx.drawImage(backdrop, 0, 0, bounds.width, bounds.height)
    })
    return
  }
  const blocks = pixelated(mark, r, scale, backdrop, bounds)
  if (!blocks) return
  if (mode === 'pixelate') {
    ctx.drawImage(blocks, r.x, r.y, r.width, r.height)
    return
  }
  // Secure: the blocks first, so no original detail is left, then the blur over them.
  drawBlurred(ctx, r, scale, (padded, pad) => {
    const pctx = padded.getContext('2d')!
    const p = pad * scale
    // The blocks stretched under the padding, so the blur's edge pulls their colours, not nothing.
    pctx.drawImage(blocks, 0, 0, padded.width, padded.height)
    pctx.drawImage(blocks, p, p, blocks.width, blocks.height)
  })
}

/**
 * Blurs a region drawn by `paint` onto a canvas padded by twice the radius,
 * then lays the blurred middle back over `r`, so the edge reads beyond it.
 */
function drawBlurred(
  ctx: CanvasRenderingContext2D,
  r: { x: number; y: number; width: number; height: number },
  scale: number,
  paint: (padded: HTMLCanvasElement, pad: number) => void,
): void {
  const pad = REDACTION_BLUR_RADIUS * 2
  const padded = document.createElement('canvas')
  padded.width = Math.max(1, Math.ceil((r.width + 2 * pad) * scale))
  padded.height = Math.max(1, Math.ceil((r.height + 2 * pad) * scale))
  paint(padded, pad)
  const blurred = document.createElement('canvas')
  blurred.width = padded.width
  blurred.height = padded.height
  const bctx = blurred.getContext('2d')
  if (!bctx) return
  bctx.filter = `blur(${REDACTION_BLUR_RADIUS * scale}px)`
  bctx.drawImage(padded, 0, 0)
  const p = pad * scale
  ctx.drawImage(blurred, p, p, r.width * scale, r.height * scale, r.x, r.y, r.width, r.height)
}

/**
 * The backdrop under the mark's rectangle, pixelated the way the app redacts
 * (see pixelate.ts), at the canvas's own resolution. Each block takes the mean
 * of its seeded sample window.
 */
function pixelated(
  mark: Mark,
  r: { x: number; y: number; width: number; height: number },
  scale: number,
  backdrop: CanvasImageSource,
  bounds: { width: number; height: number },
): HTMLCanvasElement | null {
  const source = document.createElement('canvas')
  source.width = Math.max(1, Math.ceil(r.width * scale))
  source.height = Math.max(1, Math.ceil(r.height * scale))
  const sourceCtx = source.getContext('2d', { willReadFrequently: true })
  if (!sourceCtx) return null
  sourceCtx.setTransform(scale, 0, 0, scale, -r.x * scale, -r.y * scale)
  sourceCtx.drawImage(backdrop, 0, 0, bounds.width, bounds.height)

  const blocks = document.createElement('canvas')
  blocks.width = source.width
  blocks.height = source.height
  const blocksCtx = blocks.getContext('2d')
  if (!blocksCtx) return null
  blocksCtx.setTransform(scale, 0, 0, scale, -r.x * scale, -r.y * scale)
  for (const cell of pixelateCells(r, markSeed(mark))) {
    const size = Math.max(1, Math.round(cell.sample.size * scale))
    const sx = Math.min(source.width - size, Math.max(0, Math.round((cell.sample.x - r.x) * scale)))
    const sy = Math.min(source.height - size, Math.max(0, Math.round((cell.sample.y - r.y) * scale)))
    blocksCtx.fillStyle = averageColor(sourceCtx.getImageData(Math.max(0, sx), Math.max(0, sy), size, size).data)
    blocksCtx.fillRect(cell.x, cell.y, cell.width, cell.height)
  }
  return blocks
}

/** Freehand strokes pass through the midpoints between samples, as the app does. */
function strokeSmooth(ctx: CanvasRenderingContext2D, mark: Mark): void {
  const pts = mark.points
  ctx.beginPath()
  ctx.moveTo(pts[0].x, pts[0].y)
  for (let i = 1; i < pts.length - 1; i++) {
    const mid = { x: (pts[i].x + pts[i + 1].x) / 2, y: (pts[i].y + pts[i + 1].y) / 2 }
    ctx.quadraticCurveTo(pts[i].x, pts[i].y, mid.x, mid.y)
  }
  const last = pts[pts.length - 1]
  ctx.lineTo(last.x, last.y)
  ctx.stroke()
}

function drawBadge(ctx: CanvasRenderingContext2D, mark: Mark, number: number, weight: number): void {
  const { x, y } = mark.points[0]
  const radius = (BADGE_DIAMETER / 2) * weight

  ctx.shadowColor = 'rgba(0, 0, 0, 0.18)'
  ctx.shadowBlur = 4 * weight
  ctx.shadowOffsetY = 1 * weight
  ctx.beginPath()
  ctx.arc(x, y, radius, 0, Math.PI * 2)
  ctx.fill()

  ctx.shadowColor = 'transparent'
  ctx.fillStyle = LIGHT_INKS.has(mark.ink) ? '#1c2030' : '#ffffff'
  ctx.font = `600 ${Math.round(14 * weight)}px -apple-system, BlinkMacSystemFont, system-ui, sans-serif`
  ctx.textAlign = 'center'
  ctx.textBaseline = 'middle'
  ctx.fillText(String(number), x, y + 0.5 * weight)
}
