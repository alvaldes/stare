// The capture card, ported from the app: CaptureCardView's size, fit and
// commands, CaptureCardCountdown's timer and CaptureCardController's stack.
// Sizes are in screen points, times in milliseconds.

/** CaptureCardView.cardSize: every card, whatever the capture's shape. */
export const CARD_SIZE = { width: 190, height: 126 } as const
/** CaptureCardView.plateInset: how far the corner controls keep from the edges. */
export const PLATE_INSET = 5
/** CaptureCardControlButton.side: the round corner controls. */
export const CONTROL_SIDE = 20
/** CaptureCardPrimaryButton.height: the labelled button in the middle. */
export const PRIMARY_HEIGHT = 24
/** How much the softened backdrop behind a fitted capture is darkened. */
export const BACKDROP_DIMMING = 0.35
/**
 * CaptureCardView.hintText names the click and the drag. The app's click
 * edits; the demo's opens the image, so it says so.
 */
export const CARD_HINT = 'Click to open · drag to share'

const MARGIN = 20
const GAP = 10
const MAXIMUM_UNLOCKED = 4

/** Where the capture sits in the card: fitted, never upscaled, centred. */
export function fitCapture(imageWidth: number, imageHeight: number) {
  const scale = Math.min(CARD_SIZE.width / imageWidth, CARD_SIZE.height / imageHeight, 1)
  const width = Math.round(imageWidth * scale)
  const height = Math.round(imageHeight * scale)
  return { x: (CARD_SIZE.width - width) / 2, y: (CARD_SIZE.height - height) / 2, width, height }
}

// MARK: Commands

export type CardAction = 'save' | 'copy' | 'copyAgain' | 'showInFinder'

/** CaptureCardAction's title (on the button or in the hint), symbol and tooltip. */
export const CARD_ACTIONS: Record<CardAction, { title: string; symbol: string; label: string }> = {
  save: { title: 'Save', symbol: 'square.and.arrow.down', label: 'Save the capture to a file' },
  copy: { title: 'Copy', symbol: 'doc.on.doc', label: 'Copy the capture to the clipboard' },
  copyAgain: { title: 'Copy again', symbol: 'doc.on.doc', label: 'Copy the capture to the clipboard again' },
  showInFinder: { title: 'Show in Finder', symbol: 'folder', label: 'Show the saved capture in Finder' },
}

/** CaptureCardDelivery: what the capture's delivery already did. */
export type Delivery = { copied: boolean; saved: boolean }

/** Not saved: Save. Saved but not copied: Copy. Both done: the file leads. */
export function primaryAction(d: Delivery): CardAction {
  if (!d.saved) return 'save'
  return d.copied ? 'showInFinder' : 'copy'
}

/** The corner companion of the primary action. */
export function secondaryAction(d: Delivery): CardAction {
  if (!d.saved) return d.copied ? 'copyAgain' : 'copy'
  return d.copied ? 'copyAgain' : 'showInFinder'
}

// MARK: Countdown

/**
 * CaptureCardCountdown: 5 s from the card appearing; the pointer over the
 * card freezes it; leaving carries on from where it froze, never with less
 * than 1.5 s; the lock stops it with a full border, and releasing the lock
 * gives the whole 5 s back. Values, so a component can keep one in state.
 */
export type Countdown = { remaining: number; runningSince: number | null; frozen: boolean; keptOpen: boolean }

export const COUNTDOWN_DURATION = 5000
const RESUME_FLOOR = 1500

export function startCountdown(now: number): Countdown {
  return { remaining: COUNTDOWN_DURATION, runningSince: now, frozen: false, keptOpen: false }
}

/** Time until the card closes itself, or null while nothing counts down. */
export function timeLeft(c: Countdown, now: number): number | null {
  if (c.runningSince === null) return null
  return Math.max(0, c.remaining - (now - c.runningSince))
}

/** How much of the border is drawn, from 1 (full) to 0. */
export function fraction(c: Countdown, now: number): number {
  if (c.keptOpen) return 1
  const left = timeLeft(c, now) ?? c.remaining
  return Math.min(Math.max(left / COUNTDOWN_DURATION, 0), 1)
}

const settle = (c: Countdown, now: number): Countdown => ({ ...c, remaining: timeLeft(c, now) ?? c.remaining })
const startIfFree = (c: Countdown, now: number): Countdown => ({ ...c, runningSince: c.frozen || c.keptOpen ? null : now })

export function freeze(c: Countdown, now: number): Countdown {
  return { ...settle(c, now), frozen: true, runningSince: null }
}

export function resume(c: Countdown, now: number): Countdown {
  if (!c.frozen) return c
  return startIfFree({ ...c, frozen: false, remaining: Math.max(c.remaining, RESUME_FLOOR) }, now)
}

export function setKeptOpen(c: Countdown, keptOpen: boolean, now: number): Countdown {
  if (keptOpen === c.keptOpen) return c
  const settled = { ...settle(c, now), keptOpen }
  if (keptOpen) return { ...settled, runningSince: null }
  return startIfFree({ ...settled, remaining: COUNTDOWN_DURATION }, now)
}

// MARK: Stack

/** Closes the oldest unlocked cards until at most four unlocked remain. */
export function evictOverflow<T extends { locked: boolean }>(cards: T[]): T[] {
  let unlocked = cards.filter((c) => !c.locked).length
  return cards.filter((card) => {
    if (card.locked || unlocked <= MAXIMUM_UNLOCKED) return true
    unlocked--
    return false
  })
}

/** Each card's distance from the bottom edge: stacked up from the corner. */
export function stackBottoms(heights: number[]): number[] {
  let bottom = MARGIN
  return heights.map((height) => {
    const at = bottom
    bottom += height + GAP
    return at
  })
}

/** Distance of the stack from the right edge. */
export const STACK_MARGIN = MARGIN
