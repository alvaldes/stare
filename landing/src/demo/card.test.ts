import { describe, expect, it } from 'vitest'
import {
  BACKDROP_DIMMING,
  CARD_ACTIONS,
  CARD_HINT,
  CARD_SIZE,
  CONTROL_SIDE,
  evictOverflow,
  fitCapture,
  fraction,
  freeze,
  PLATE_INSET,
  PRIMARY_HEIGHT,
  primaryAction,
  resume,
  secondaryAction,
  setKeptOpen,
  stackBottoms,
  startCountdown,
  timeLeft,
} from './card'
import { resolveKey } from './keymap'
import { TRAILING_ITEMS } from './toolbar'

describe('the capture card, as CaptureCardView draws it', () => {
  it('is always 190×126 pt, the capture fitted inside, never upscaled, centred', () => {
    expect(CARD_SIZE).toEqual({ width: 190, height: 126 })
    // The demo screen is 1200×720: width-bound, so 190×114 with 6 pt above and below.
    expect(fitCapture(1200, 720)).toEqual({ x: 0, y: 6, width: 190, height: 114 })
    expect(fitCapture(60, 40)).toEqual({ x: 65, y: 43, width: 60, height: 40 })
    expect(fitCapture(400, 800)).toEqual({ x: 63.5, y: 0, width: 63, height: 126 })
  })

  it('keeps its corner controls 5 pt in, 20 pt round, and a 24 pt labelled button', () => {
    expect(PLATE_INSET).toBe(5)
    expect(CONTROL_SIDE).toBe(20)
    expect(PRIMARY_HEIGHT).toBe(24)
    expect(BACKDROP_DIMMING).toBe(0.35)
  })

  it('offers what the delivery has not done yet: Save, with Copy again beside it, after a clipboard capture', () => {
    expect(primaryAction({ copied: true, saved: false })).toBe('save')
    expect(secondaryAction({ copied: true, saved: false })).toBe('copyAgain')
    expect(primaryAction({ copied: false, saved: false })).toBe('save')
    expect(secondaryAction({ copied: false, saved: false })).toBe('copy')
    expect(primaryAction({ copied: false, saved: true })).toBe('copy')
    expect(secondaryAction({ copied: false, saved: true })).toBe('showInFinder')
    expect(primaryAction({ copied: true, saved: true })).toBe('showInFinder')
    expect(secondaryAction({ copied: true, saved: true })).toBe('copyAgain')
    expect(CARD_ACTIONS.save).toMatchObject({ title: 'Save', label: 'Save the capture to a file' })
    expect(CARD_ACTIONS.copyAgain.title).toBe('Copy again')
    expect(CARD_ACTIONS.showInFinder.title).toBe('Show in Finder')
  })

  it('names its gestures in the hint line', () => {
    expect(CARD_HINT).toBe('Click to open · drag to share')
  })

  it('keeps at most four unlocked cards, closing the oldest unlocked first', () => {
    const cards = [
      { id: 1, locked: true },
      { id: 2, locked: false },
      { id: 3, locked: false },
      { id: 4, locked: false },
      { id: 5, locked: false },
      { id: 6, locked: false },
    ]
    expect(evictOverflow(cards).map((c) => c.id)).toEqual([1, 3, 4, 5, 6])
  })

  it('stacks cards up from the corner, 20 pt from the edge and 10 pt apart', () => {
    expect(stackBottoms([126, 126, 126])).toEqual([20, 156, 292])
  })
})

describe('the card countdown, as CaptureCardCountdown runs it', () => {
  it('runs 5 s from the card appearing and drains the border with it', () => {
    const c = startCountdown(0)
    expect(timeLeft(c, 0)).toBe(5000)
    expect(fraction(c, 2500)).toBe(0.5)
    expect(timeLeft(c, 6000)).toBe(0)
  })

  it('freezes under the pointer and carries on from there, never with less than 1.5 s', () => {
    let c = freeze(startCountdown(0), 1000)
    expect(timeLeft(c, 9000)).toBeNull()
    expect(fraction(c, 9000)).toBe(0.8)
    c = resume(c, 9000)
    expect(timeLeft(c, 9000)).toBe(4000)
    const late = resume(freeze(startCountdown(0), 4500), 6000)
    expect(timeLeft(late, 6000)).toBe(1500)
  })

  it('stops while locked with a full border, and gives the whole 5 s back when unlocked', () => {
    let c = setKeptOpen(startCountdown(0), true, 3000)
    expect(timeLeft(c, 9000)).toBeNull()
    expect(fraction(c, 9000)).toBe(1)
    c = setKeptOpen(c, false, 9000)
    expect(timeLeft(c, 9000)).toBe(5000)
  })

  it('stays frozen when unlocked under the pointer', () => {
    const c = setKeptOpen(setKeptOpen(freeze(startCountdown(0), 1000), true, 1000), false, 2000)
    expect(timeLeft(c, 2000)).toBeNull()
    expect(timeLeft(resume(c, 3000), 3000)).toBe(5000)
  })
})

describe('the end of the bar, as ToolbarView lays it out', () => {
  it('ends with undo, redo, clear, done and the gripper, and has no capture button', () => {
    expect(TRAILING_ITEMS).toEqual(['undo', 'redo', 'clear', 'close', 'gripper'])
  })

  it('starts drawing again with ⌥⇧A, matched by key position since a Mac types Å', () => {
    const chord = { key: 'Å', code: 'KeyA', metaKey: false, ctrlKey: false, shiftKey: true, altKey: true }
    expect(resolveKey(chord)).toEqual({ type: 'start' })
    expect(resolveKey({ ...chord, shiftKey: false })).toBeNull()
  })
})
