import { describe, expect, it } from 'vitest'
import { resolveKey } from './keymap'
import { DEFAULT_SIZE_STEP, isSized, SIZE_WEIGHTS, sizeHint, sizeWeight, stepSize } from './model'

const bare = (key: string) => ({ key, metaKey: false, ctrlKey: false, shiftKey: false, altKey: false })

describe('size keys, as in the app (MarkSize)', () => {
  it('step the size down with [ and up with ]', () => {
    expect(resolveKey(bare('['))).toEqual({ type: 'size', delta: -1 })
    expect(resolveKey(bare(']'))).toEqual({ type: 'size', delta: 1 })
  })

  it('leave ⌘[ and ⌘] to the browser', () => {
    expect(resolveKey({ ...bare('['), metaKey: true })).toBeNull()
    expect(resolveKey({ ...bare(']'), ctrlKey: true })).toBeNull()
  })

  it('walk six steps from x0.5 to x3, starting at today’s look', () => {
    expect(SIZE_WEIGHTS).toEqual([0.5, 0.75, 1, 1.5, 2, 3])
    expect(SIZE_WEIGHTS[DEFAULT_SIZE_STEP]).toBe(1)
  })

  it('clamp at both ends', () => {
    expect(stepSize(0, -1)).toBe(0)
    expect(stepSize(5, 1)).toBe(5)
    expect(stepSize(DEFAULT_SIZE_STEP, 1)).toBe(3)
  })

  it('size only the tools that draw a line, a badge or text', () => {
    for (const tool of ['pen', 'highlighter', 'line', 'arrow', 'rectangle', 'ellipse', 'laser', 'number', 'text'] as const) {
      expect(isSized(tool)).toBe(true)
    }
    for (const tool of ['eraser', 'blur', 'spotlight'] as const) {
      expect(isSized(tool)).toBe(false)
      expect(sizeWeight(tool, 5)).toBe(1)
    }
    expect(sizeWeight('pen', 5)).toBe(3)
  })

  it('name the tool and its step in the hint, like the overlay', () => {
    expect(sizeHint('pen', 3)).toBe('Pen size 4/6')
    expect(sizeHint('blur', 3)).toBe('Blur has no size')
  })
})

describe('size keys on layouts that type brackets with ⌥', () => {
  it('still step the size', () => {
    expect(resolveKey({ ...bare('['), altKey: true })).toEqual({ type: 'size', delta: -1 })
  })
})
