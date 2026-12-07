import { describe, expect, it } from 'vitest'
import { DEFAULT_STYLE, REDACTION_STYLES, type MarkStyle } from './model'
import { DrawingSession } from './session'
import { applyChoice, chosenChoice, cycleStyle, pressTool, styleChoices } from './styleStrip'

describe('the redaction modes, as RedactionStyle names them', () => {
  it('are Pixelate, Blur (secure), Blur (smooth) and Black Out, in the menu order', () => {
    expect(REDACTION_STYLES.map((r) => r.title)).toEqual(['Pixelate', 'Blur (secure)', 'Blur (smooth)', 'Black Out'])
  })

  it('start on Pixelate, an outline and an open head, as a fresh install does', () => {
    expect(DEFAULT_STYLE).toEqual({ filled: false, arrowHead: 'open', redaction: 'pixelate' })
  })
})

describe('the style strip, as ToolStyleStrip offers it', () => {
  it('offers the four modes for the blur, the head for the arrow and the fill for the shapes', () => {
    expect(styleChoices('blur').map((c) => c.label)).toEqual(['Pixelate', 'Secure', 'Smooth', 'Black Out'])
    expect(styleChoices('blur').map((c) => c.help)).toEqual(['Pixelate', 'Blur (secure)', 'Blur (smooth)', 'Black Out'])
    expect(styleChoices('arrow').map((c) => c.label)).toEqual(['Open head', 'Filled head'])
    expect(styleChoices('rectangle').map((c) => c.label)).toEqual(['Outline', 'Filled'])
    expect(styleChoices('ellipse').map((c) => c.label)).toEqual(['Outline', 'Filled'])
  })

  it('shows no strip for a tool without a style', () => {
    for (const tool of ['pen', 'highlighter', 'line', 'text', 'number', 'eraser', 'laser', 'spotlight'] as const) {
      expect(styleChoices(tool)).toEqual([])
      expect(chosenChoice(tool, DEFAULT_STYLE)).toBeNull()
    }
  })

  it('marks the armed choice and arms another without touching the other styles', () => {
    expect(chosenChoice('blur', DEFAULT_STYLE)?.label).toBe('Pixelate')
    const blackOut = applyChoice(styleChoices('blur')[3], DEFAULT_STYLE)
    expect(blackOut).toEqual({ ...DEFAULT_STYLE, redaction: 'blackOut' })
    const filled = applyChoice(styleChoices('rectangle')[1], blackOut)
    expect(filled).toEqual({ filled: true, arrowHead: 'open', redaction: 'blackOut' })
    // Rectangle and ellipse share the one fill.
    expect(chosenChoice('ellipse', filled)?.label).toBe('Filled')
  })

  it('cycles to the next choice, wrapping after the last', () => {
    let style: MarkStyle = DEFAULT_STYLE
    const seen: string[] = []
    for (let i = 0; i < 5; i++) {
      style = cycleStyle('blur', style)
      seen.push(chosenChoice('blur', style)!.label)
    }
    expect(seen).toEqual(['Secure', 'Smooth', 'Black Out', 'Pixelate', 'Secure'])
    expect(cycleStyle('arrow', DEFAULT_STYLE).arrowHead).toBe('filled')
    expect(cycleStyle('pen', DEFAULT_STYLE)).toEqual(DEFAULT_STYLE)
  })
})

describe("pressing a tool's key", () => {
  it('arms another tool and leaves the styles alone', () => {
    expect(pressTool('pen', 'blur', DEFAULT_STYLE)).toEqual({ tool: 'blur', style: DEFAULT_STYLE })
  })

  it('cycles the style when the tool is already armed (B, A, R or O again)', () => {
    expect(pressTool('blur', 'blur', DEFAULT_STYLE).style.redaction).toBe('secure')
    expect(pressTool('arrow', 'arrow', DEFAULT_STYLE).style.arrowHead).toBe('filled')
    expect(pressTool('rectangle', 'rectangle', DEFAULT_STYLE).style.filled).toBe(true)
    expect(pressTool('ellipse', 'ellipse', DEFAULT_STYLE).style.filled).toBe(true)
  })

  it('changes nothing when the armed tool has no style', () => {
    expect(pressTool('pen', 'pen', DEFAULT_STYLE)).toEqual({ tool: 'pen', style: DEFAULT_STYLE })
  })
})

describe('a blur mark keeps the mode it was drawn with', () => {
  it('stores a non-default mode and leaves Pixelate implicit', () => {
    const session = new DrawingSession()
    session.begin({ x: 0, y: 0 }, 'blur', 'red', 1, 0, { ...DEFAULT_STYLE, redaction: 'blackOut' })
    session.extend({ x: 80, y: 40 })
    session.end()
    session.begin({ x: 100, y: 0 }, 'blur', 'red', 1, 0, DEFAULT_STYLE)
    session.extend({ x: 180, y: 40 })
    session.end()
    const [first, second] = session.marks
    expect(first.redaction).toBe('blackOut')
    expect(second.redaction).toBeUndefined()
  })

  it('never puts a mode on another tool', () => {
    const session = new DrawingSession()
    session.begin({ x: 0, y: 0 }, 'rectangle', 'red', 1, 0, { ...DEFAULT_STYLE, redaction: 'smooth' })
    session.extend({ x: 80, y: 40 })
    session.end()
    expect(session.marks[0].redaction).toBeUndefined()
  })
})
