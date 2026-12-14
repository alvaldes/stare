import { existsSync } from 'node:fs'
import { resolve } from 'node:path'
import { describe, expect, it } from 'vitest'
import { ACTION_SYMBOLS, ALL_SYMBOLS, symbolStyle, TOOL_SYMBOLS, toolGlyph } from './icons'
import { DEFAULT_STYLE, type MarkStyle, TOOLS } from './model'

describe('the bar draws the app’s SF Symbols', () => {
  it('uses Tool.symbolName for every tool, textformat (Aa) for text', () => {
    expect(TOOL_SYMBOLS).toEqual({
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
    })
    expect(Object.keys(TOOL_SYMBOLS).sort()).toEqual(TOOLS.map((t) => t.id).sort())
  })

  it('uses the bar’s own undo, redo, clear, done and ⁞ symbols', () => {
    expect(ACTION_SYMBOLS).toMatchObject({
      undo: 'arrow.uturn.backward',
      redo: 'arrow.uturn.forward',
      clear: 'trash',
      close: 'xmark',
      more: 'ellipsis',
    })
  })

  it('ships a rendered mask for every symbol it names', () => {
    for (const name of ALL_SYMBOLS) expect(existsSync(resolve('public/sf', `${name}.png`)), name).toBe(true)
  })

  it('masks with the symbol file at the requested size', () => {
    expect(symbolStyle('trash', 20)).toEqual({ width: '20px', height: '20px', maskImage: 'url("/sf/trash.png")', webkitMaskImage: 'url("/sf/trash.png")' })
  })
})

describe('a styled tool’s cell shows its armed style, like ToolbarView.styleGlyph', () => {
  const style = (over: Partial<MarkStyle>): MarkStyle => ({ ...DEFAULT_STYLE, ...over })

  it('draws both shapes filled while the one shared fill is on (9)', () => {
    expect(toolGlyph('rectangle', DEFAULT_STYLE)).toBe('rectangle')
    expect(toolGlyph('ellipse', DEFAULT_STYLE)).toBe('circle')
    expect(toolGlyph('rectangle', style({ filled: true }))).toBe('rectangle.fill')
    expect(toolGlyph('ellipse', style({ filled: true }))).toBe('circle.fill')
  })

  it('draws the arrow with the armed head (0), as ToolbarArrowGlyph does', () => {
    expect(toolGlyph('arrow', DEFAULT_STYLE)).toBe('arrow.head.open')
    expect(toolGlyph('arrow', style({ arrowHead: 'filled' }))).toBe('arrow.head.filled')
  })

  it('draws the blur as its mode, Smooth keeping the tool’s own symbol', () => {
    expect(toolGlyph('blur', style({ redaction: 'pixelate' }))).toBe('square.grid.3x3.fill')
    expect(toolGlyph('blur', style({ redaction: 'secure' }))).toBe('eye.slash')
    expect(toolGlyph('blur', style({ redaction: 'smooth' }))).toBe('camera.filters')
    expect(toolGlyph('blur', style({ redaction: 'blackOut' }))).toBe('rectangle.inset.filled')
  })

  it('leaves every other tool on its own symbol', () => {
    const all = style({ filled: true, arrowHead: 'filled', redaction: 'blackOut' })
    for (const tool of ['pen', 'highlighter', 'line', 'text', 'number', 'laser', 'eraser', 'spotlight'] as const) {
      expect(toolGlyph(tool, all)).toBe(TOOL_SYMBOLS[tool])
    }
  })
})
