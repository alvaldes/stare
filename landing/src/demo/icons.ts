// The SF Symbols the app's bar draws (StareCore Tool.symbolName, ToolbarView's
// action buttons and ToolbarOverflowSpec.glyph). Each one is rendered by
// AppKit at the app's size and weight into public/sf/<name>.png (4×, black
// on transparent), and the page uses it as a mask filled with currentColor,
// so it takes the button's colour like the app's template images do.
import type { MarkStyle, RedactionStyle, ToolId } from './model'

export const TOOL_SYMBOLS: Record<ToolId, string> = {
  pen: 'pencil.tip',
  highlighter: 'highlighter',
  arrow: 'arrow.up.right',
  line: 'line.diagonal',
  rectangle: 'rectangle',
  ellipse: 'circle',
  text: 'textformat',
  number: '1.circle',
  laser: 'sparkles',
  eraser: 'eraser',
  blur: 'camera.filters',
  spotlight: 'sun.max',
}

export const ACTION_SYMBOLS = {
  undo: 'arrow.uturn.backward',
  redo: 'arrow.uturn.forward',
  clear: 'trash',
  /** "Done (esc)": leaves drawing mode. */
  close: 'xmark',
  /** Only the S keycap of the shortcuts keyboard; the bar has no capture button. */
  capture: 'camera.viewfinder',
  more: 'ellipsis',
  fill: 'square.lefthalf.filled',
  arrowHead: 'arrowtriangle.right.fill',
} as const

/** One symbol per redaction mode (ToolbarView.redactionSymbol): Smooth keeps the blur tool's own. */
export const REDACTION_SYMBOLS: Record<RedactionStyle, string> = {
  pixelate: 'square.grid.3x3.fill',
  secure: 'eye.slash',
  smooth: TOOL_SYMBOLS.blur,
  blackOut: 'rectangle.inset.filled',
}

/**
 * The arrow's own glyph (ToolbarArrowGlyph): the app draws the shaft and the
 * armed head itself, since the symbol set has no filled-head arrow.
 */
export const ARROW_HEAD_SYMBOLS = { open: 'arrow.head.open', filled: 'arrow.head.filled' } as const

/**
 * The symbol a tool's cell on the bar draws under the armed styles
 * (ToolbarView.styleGlyph): both shapes filled while the shared fill is on, the
 * arrow with its head, the blur as its mode. Every other tool keeps its own.
 */
export function toolGlyph(tool: ToolId, style: MarkStyle): string {
  switch (tool) {
    case 'rectangle':
      return style.filled ? 'rectangle.fill' : TOOL_SYMBOLS.rectangle
    case 'ellipse':
      return style.filled ? 'circle.fill' : TOOL_SYMBOLS.ellipse
    case 'arrow':
      return ARROW_HEAD_SYMBOLS[style.arrowHead]
    case 'blur':
      return REDACTION_SYMBOLS[style.redaction]
    default:
      return TOOL_SYMBOLS[tool]
  }
}

/**
 * The capture card's symbols, rendered like the app draws them: the corner
 * controls 9 pt bold on their 20 pt circle (CaptureCardControlButton), the
 * labelled button's 10 pt semibold on a 14 pt canvas (CaptureCardPrimaryButton).
 */
export const CARD_SYMBOLS = {
  close: 'card.xmark',
  pinToScreen: 'card.pin',
  keepOpen: 'card.lock.open',
  keptOpen: 'card.lock.fill',
  copy: 'card.doc.on.doc',
  showInFinder: 'card.folder',
} as const

/** The labelled button's leading symbol for each of CaptureCardAction's symbols. */
export const PILL_SYMBOLS: Record<string, string> = {
  'square.and.arrow.down': 'pill.square.and.arrow.down',
  'doc.on.doc': 'pill.doc.on.doc',
  folder: 'pill.folder',
}

/** A corner control's symbol for each of CaptureCardAction's symbols. */
export const CARD_ACTION_SYMBOLS: Record<string, string> = {
  'doc.on.doc': CARD_SYMBOLS.copy,
  folder: CARD_SYMBOLS.showInFinder,
}

/** Every symbol the page uses; each must exist in public/sf. */
export const ALL_SYMBOLS: readonly string[] = [
  ...Object.values(TOOL_SYMBOLS),
  ...Object.values(ACTION_SYMBOLS),
  ...Object.values(REDACTION_SYMBOLS),
  ...Object.values(ARROW_HEAD_SYMBOLS),
  'rectangle.fill',
  'circle.fill',
  ...Object.values(CARD_SYMBOLS),
  ...Object.values(PILL_SYMBOLS),
]

/**
 * Inline style for a symbol mask `size` pixels square. The symbol sits on a
 * 26-point canvas, so at 26 px it is exactly the size the app's bar shows.
 * Pair it with the `sf-symbol` class.
 */
export function symbolStyle(name: string, size: number | string = 26): Record<string, string> {
  const box = typeof size === 'number' ? `${size}px` : size
  const url = `url("/sf/${name}.png")`
  return { width: box, height: box, maskImage: url, webkitMaskImage: url }
}
