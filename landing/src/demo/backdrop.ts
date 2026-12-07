// StareCore's capture backdrop, in the units the landing preview draws:
// CaptureBackdropRatio (Auto and the fixed shapes, the 3×3 alignment),
// CaptureBackdrop.canvasSize (the frame that holds the capture plus the
// margin) and the first rich gradients of CaptureBackdropLibrary, painted the
// way CaptureBackdrop.drawMesh paints them.

export type Size = { width: number; height: number }

export const BACKDROP_RATIOS = ['auto', '1:1', '4:3', '3:2', '16:10', '16:9', '3:4', '9:16'] as const
export type BackdropRatio = (typeof BACKDROP_RATIOS)[number]

/** CaptureBackdropRatio.autoAspectLimit: the widest and tallest shape Auto follows. */
export const AUTO_ASPECT_LIMIT = { lower: 1 / 3, upper: 3 }

/** The canvas' width over its height for a capture of this size. */
export function ratioAspect(ratio: BackdropRatio, capture: Size): number {
  if (ratio === 'auto') {
    if (capture.width <= 0 || capture.height <= 0) return 1
    const shape = capture.width / capture.height
    return Math.min(Math.max(shape, AUTO_ASPECT_LIMIT.lower), AUTO_ASPECT_LIMIT.upper)
  }
  const [w, h] = ratio.split(':').map(Number)
  return w / h
}

/**
 * The frame in the ratio that still holds the capture plus `side` on every
 * side, in whole pixels rounded up. Growing the padding grows the frame
 * without changing its shape; with no margin under Auto it is the capture.
 */
export function canvasSize(capture: Size, side: number, ratio: BackdropRatio): Size {
  if (side === 0 && ratio === 'auto') return { ...capture }
  const innerWidth = capture.width + 2 * side
  const innerHeight = capture.height + 2 * side
  const aspect = ratioAspect(ratio, capture)
  const height = Math.max(innerHeight, innerWidth / aspect)
  const width = height * aspect
  const tolerance = 1e-6
  return {
    width: Math.max(innerWidth, Math.ceil(width - tolerance)),
    height: Math.max(innerHeight, Math.ceil(height - tolerance)),
  }
}

/** CaptureBackdropAlignment, row by row, with the share of the slack before the capture. */
export const ALIGNMENTS = [
  { id: 'topLeading', name: 'Top left', x: 0, y: 0 },
  { id: 'top', name: 'Top', x: 0.5, y: 0 },
  { id: 'topTrailing', name: 'Top right', x: 1, y: 0 },
  { id: 'leading', name: 'Left', x: 0, y: 0.5 },
  { id: 'center', name: 'Centre', x: 0.5, y: 0.5 },
  { id: 'trailing', name: 'Right', x: 1, y: 0.5 },
  { id: 'bottomLeading', name: 'Bottom left', x: 0, y: 1 },
  { id: 'bottom', name: 'Bottom', x: 0.5, y: 1 },
  { id: 'bottomTrailing', name: 'Bottom right', x: 1, y: 1 },
] as const
export type AlignmentId = (typeof ALIGNMENTS)[number]['id']

/** Where the capture sits in the frame, as fractions of the frame's size. */
export type BackdropLayout = { canvas: Size; x: number; y: number; width: number; height: number }

export function backdropLayout(capture: Size, side: number, ratio: BackdropRatio, alignment: AlignmentId): BackdropLayout {
  const canvas = canvasSize(capture, side, ratio)
  const place = ALIGNMENTS.find((a) => a.id === alignment) ?? ALIGNMENTS[4]
  const slackX = canvas.width - capture.width - 2 * side
  const slackY = canvas.height - capture.height - 2 * side
  return {
    canvas,
    x: (side + slackX * place.x) / canvas.width,
    y: (side + slackY * place.y) / canvas.height,
    width: capture.width / canvas.width,
    height: capture.height / canvas.height,
  }
}

type Blob = { colour: string; x: number; y: number; radius: number }
export type MeshGradient = { name: string; start: string; end: string; blobs: Blob[] }

const mesh = (name: string, start: string, end: string, blobs: [string, number, number, number][]): MeshGradient => ({
  name,
  start,
  end,
  blobs: blobs.map(([colour, x, y, radius]) => ({ colour, x, y, radius })),
})

/** The first eight of CaptureBackdropLibrary.richGradients, in order. */
export const BACKDROP_GRADIENTS: MeshGradient[] = [
  mesh('Sunset', '#FF5F6D', '#FFC371', [['#C2185B', 0.15, 0.85, 0.7], ['#FFE29F', 0.9, 0.15, 0.6]]),
  mesh('Aurora', '#0B1D3A', '#1A0B3A', [['#00F5A0', 0.2, 0.25, 0.65], ['#7B2FF7', 0.85, 0.8, 0.7], ['#00D9F5', 0.75, 0.2, 0.45]]),
  mesh('Deep sea', '#0F2027', '#2C5364', [['#00C9FF', 0.8, 0.2, 0.7], ['#1E3C72', 0.1, 0.9, 0.6]]),
  mesh('Peach', '#FFDEE9', '#FFC3A0', [['#B5FFFC', 0.85, 0.85, 0.7], ['#FF9A9E', 0.1, 0.15, 0.55]]),
  mesh('Lavender', '#E0C3FC', '#8EC5FC', [['#F9C5D1', 0.15, 0.8, 0.6], ['#A18CD1', 0.85, 0.2, 0.6]]),
  mesh('Forest', '#134E5E', '#71B280', [['#F9D423', 0.9, 0.1, 0.55], ['#0B3D2E', 0.1, 0.9, 0.7]]),
  mesh('Blush', '#FF9A9E', '#FAD0C4', [['#A18CD1', 0.85, 0.85, 0.7], ['#FBC2EB', 0.15, 0.2, 0.6]]),
  mesh('Midnight', '#141E30', '#243B55', [['#8E2DE2', 0.8, 0.75, 0.65], ['#4A00E0', 0.15, 0.2, 0.5]]),
]

const percent = (value: number) => `${Math.round(value * 100)}%`

/**
 * A CSS background for a rich gradient: the diagonal from the top left to the
 * bottom right, then each blob as a radial fade from its colour at 0.95 to
 * nothing, sized by the frame's longer side: `reach` in pixels when given,
 * otherwise cqmax (so the frame must be a size container).
 */
export function meshBackground(gradient: MeshGradient, reach?: number): string {
  const size = (radius: number) => (reach ? `${Math.round(radius * reach)}px` : `calc(${Math.round(radius * 100)}cqmax)`)
  const blobs = gradient.blobs.map(
    (b) => `radial-gradient(circle ${size(b.radius)} at ${percent(b.x)} ${percent(b.y)}, ${b.colour}F2, ${b.colour}00)`,
  )
  // CSS paints the first layer on top, so the blobs come first, in reverse.
  return [...blobs.reverse(), `linear-gradient(to bottom right, ${gradient.start}, ${gradient.end})`].join(', ')
}
