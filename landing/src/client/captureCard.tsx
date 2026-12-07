// The demo's capture card, drawn like the app's CaptureCardView: the capture
// fitted on a softened copy of itself, commands that come up on hover, and a
// border that drains as the countdown runs. See demo/card.ts for the rules.
import { useEffect, useRef, useState } from 'hono/jsx'
import {
  BACKDROP_DIMMING,
  CARD_ACTIONS,
  CARD_HINT,
  CARD_SIZE,
  type CardAction,
  CONTROL_SIDE,
  type Countdown,
  type Delivery,
  fitCapture,
  fraction,
  freeze,
  PLATE_INSET,
  PRIMARY_HEIGHT,
  primaryAction,
  resume,
  secondaryAction,
  setKeptOpen,
  STACK_MARGIN,
  startCountdown,
  timeLeft,
} from '../demo/card'
import { CARD_ACTION_SYMBOLS, CARD_SYMBOLS, PILL_SYMBOLS, symbolStyle } from '../demo/icons'

/** Screen points as CSS: the cards layer is a container 1200 points wide. */
export const pt = (points: number) => `calc(${points} * var(--pt))`

export interface Capture {
  id: number
  url: string
  blob: Blob
  width: number
  height: number
  locked: boolean
  delivery: Delivery
}

/** CaptureCardCountdownRing: 1.5 pt blue over a 3 pt dark under-stroke, dimmed while frozen. */
const RING = { line: 1.5, under: 3, color: 'rgb(89 168 255)', underColor: 'rgb(0 0 0 / 0.55)', frozenOpacity: 0.45 }

export function CaptureCard(props: {
  capture: Capture
  bottom: number
  onDismiss: () => void
  onLock: (locked: boolean) => void
  onPinToScreen: () => void
  onAction: (action: CardAction) => void
}) {
  const { capture } = props
  const [countdown, setCountdown] = useState<Countdown>(() => startCountdown(performance.now()))
  const [shown, setShown] = useState(false)
  // The hint names the control under the pointer, as CaptureCardView.sayInHint does.
  const [hint, setHint] = useState<string | null>(null)
  const ring = useRef<SVGGElement>(null)
  const countdownRef = useRef(countdown)
  countdownRef.current = countdown

  // Drain the border every frame and close the card when it runs out.
  useEffect(() => {
    let frame = 0
    const tick = () => {
      const now = performance.now()
      const c = countdownRef.current
      ring.current?.style.setProperty('--left', String(fraction(c, now)))
      if (timeLeft(c, now) === 0) return props.onDismiss()
      frame = requestAnimationFrame(tick)
    }
    frame = requestAnimationFrame(tick)
    return () => cancelAnimationFrame(frame)
  }, [])

  const enter = () => {
    setShown(true)
    setCountdown((c) => freeze(c, performance.now()))
  }
  const leave = () => {
    setShown(false)
    setHint(null)
    setCountdown((c) => resume(c, performance.now()))
  }
  const toggleLock = () => {
    const locked = !capture.locked
    setCountdown((c) => setKeptOpen(c, locked, performance.now()))
    props.onLock(locked)
  }

  const fit = fitCapture(capture.width, capture.height)
  const primary = CARD_ACTIONS[primaryAction(capture.delivery)]
  const secondary = secondaryAction(capture.delivery)

  const corner = (place: { left?: number; right?: number; top?: number; bottom?: number }, symbol: string, name: string, label: string, onClick: () => void, active = false) => (
    <button
      type="button"
      aria-label={label}
      title={label}
      onClick={(event: MouseEvent) => {
        event.preventDefault()
        onClick()
      }}
      onMouseEnter={() => setHint(name)}
      onMouseLeave={() => setHint(null)}
      onFocus={() => setHint(name)}
      onBlur={() => setHint(null)}
      class={`pointer-events-auto absolute grid place-items-center rounded-full border-[0.5px] border-white/20 transition-colors ${
        active ? 'bg-[rgb(89_168_255)] text-graphite' : 'bg-[rgb(31_33_38/0.8)] text-white hover:bg-[rgb(61_64_74/0.95)]'
      }`}
      style={{
        ...Object.fromEntries(Object.entries(place).map(([k, v]) => [k, pt(v as number)])),
        width: pt(CONTROL_SIDE),
        height: pt(CONTROL_SIDE),
      }}
    >
      <span aria-hidden="true" class="sf-symbol" style={symbolStyle(symbol, pt(CONTROL_SIDE))} />
    </button>
  )

  return (
    <div
      onMouseEnter={enter}
      onMouseLeave={leave}
      onFocusIn={enter}
      onFocusOut={(event: FocusEvent) => {
        if (!(event.currentTarget as HTMLElement).contains(event.relatedTarget as Node)) leave()
      }}
      class="capture-card pointer-events-auto absolute cursor-default overflow-hidden shadow-card"
      style={{
        right: pt(STACK_MARGIN),
        bottom: pt(props.bottom),
        width: pt(CARD_SIZE.width),
        height: pt(CARD_SIZE.height),
        borderRadius: pt(10),
      }}
    >
      {/* The capture fitted, never stretched; the room around it is a softened, darkened copy. */}
      <img src={capture.url} alt="" aria-hidden="true" class="absolute inset-0 size-full scale-110 object-cover blur-md" />
      <div aria-hidden="true" class="absolute inset-0 bg-black" style={{ opacity: BACKDROP_DIMMING }} />
      <a
        href={capture.url}
        target="_blank"
        rel="noopener"
        aria-label="Open the capture"
        title={CARD_HINT}
        draggable
        onDragEnd={(event: DragEvent) => {
          // A drop another app took closes the card, unless it is locked.
          if (event.dataTransfer?.dropEffect !== 'none' && !capture.locked) props.onDismiss()
        }}
        class="absolute block"
        style={{ left: pt(fit.x), top: pt(fit.y), width: pt(fit.width), height: pt(fit.height) }}
      >
        <img src={capture.url} alt="Your capture with marks" class="block size-full" draggable="false" />
      </a>

      {/* The hover layer: a scrim and the commands. Only the buttons take clicks. */}
      <div
        class={`pointer-events-none absolute inset-0 transition-opacity duration-150 motion-reduce:transition-none ${shown ? 'opacity-100' : 'opacity-0'}`}
        style={{ background: 'linear-gradient(to bottom, rgb(0 0 0 / 0.55), rgb(0 0 0 / 0.25) 40%, rgb(0 0 0 / 0.6))' }}
      >
        {corner({ left: PLATE_INSET, top: PLATE_INSET }, CARD_SYMBOLS.close, 'Close', 'Close the card', props.onDismiss)}
        {corner({ right: PLATE_INSET, top: PLATE_INSET }, CARD_SYMBOLS.pinToScreen, 'Pin to screen', 'Pin the capture to the screen', props.onPinToScreen)}
        {corner(
          { left: PLATE_INSET, bottom: PLATE_INSET },
          capture.locked ? CARD_SYMBOLS.keptOpen : CARD_SYMBOLS.keepOpen,
          capture.locked ? 'Let it close' : 'Keep open',
          capture.locked ? 'Let the card close by itself' : 'Keep the card open',
          toggleLock,
          capture.locked,
        )}
        {corner(
          { right: PLATE_INSET, bottom: PLATE_INSET },
          CARD_ACTION_SYMBOLS[CARD_ACTIONS[secondary].symbol],
          CARD_ACTIONS[secondary].title,
          CARD_ACTIONS[secondary].label,
          () => props.onAction(secondary),
        )}

        <button
          type="button"
          title={primary.label}
          onClick={() => props.onAction(primaryAction(capture.delivery))}
          class="pointer-events-auto absolute top-1/2 left-1/2 flex -translate-x-1/2 -translate-y-1/2 items-center rounded-full bg-white/92 font-mac font-semibold whitespace-nowrap text-graphite hover:bg-white"
          style={{ height: pt(PRIMARY_HEIGHT), paddingInline: pt(10), gap: pt(3), fontSize: pt(11), maxWidth: pt(CARD_SIZE.width - 2 * PLATE_INSET) }}
        >
          <span aria-hidden="true" class="sf-symbol" style={symbolStyle(PILL_SYMBOLS[primary.symbol], pt(14))} />
          {primary.title}
        </button>

        {/* The hint line, between the two bottom corners; it names the control under the pointer. */}
        <span
          aria-hidden="true"
          class="absolute flex items-center justify-center overflow-hidden font-mac font-medium whitespace-nowrap text-white/72"
          style={{
            left: pt(PLATE_INSET + CONTROL_SIDE + 4),
            right: pt(PLATE_INSET + CONTROL_SIDE + 4),
            bottom: pt(PLATE_INSET),
            height: pt(CONTROL_SIDE),
            fontSize: pt(9),
          }}
        >
          {hint ?? CARD_HINT}
        </span>
      </div>

      {/* CaptureCardCountdownRing: the card's only border, draining from the top-left corner. */}
      <svg aria-hidden="true" viewBox={`0 0 ${CARD_SIZE.width} ${CARD_SIZE.height}`} class="pointer-events-none absolute inset-0 size-full overflow-visible">
        <g ref={ring} style={{ '--left': '1', opacity: countdown.frozen && !countdown.keptOpen ? RING.frozenOpacity : 1 } as Record<string, string | number>}>
          {[
            [RING.underColor, RING.under],
            [RING.color, RING.line],
          ].map(([stroke, width]) => (
            <rect
              x={0.75}
              y={0.75}
              width={CARD_SIZE.width - 1.5}
              height={CARD_SIZE.height - 1.5}
              rx={10}
              pathLength={1}
              fill="none"
              stroke={stroke as string}
              stroke-width={width as number}
              style={{ strokeDasharray: 'var(--left) 1' }}
            />
          ))}
        </g>
      </svg>
    </div>
  )
}

/** A capture pinned to the screen: the picture floating over the pretend Mac, dragged anywhere, ✕ to close. */
export function FloatingCapture(props: { url: string; start: { right: number; bottom: number }; width: number; aspect: number; onClose: () => void }) {
  const [at, setAt] = useState(props.start)
  const drag = useRef<{ x: number; y: number; right: number; bottom: number; scale: number } | null>(null)
  return (
    <div
      role="img"
      aria-label="Your capture, pinned to the screen"
      class="group/float pointer-events-auto absolute cursor-grab touch-none overflow-hidden rounded-[6px] shadow-window active:cursor-grabbing"
      style={{ right: pt(at.right), bottom: pt(at.bottom), width: pt(props.width), aspectRatio: String(props.aspect) }}
      onPointerDown={(event: PointerEvent) => {
        const el = event.currentTarget as HTMLElement
        el.setPointerCapture(event.pointerId)
        // Screen points per CSS pixel, from the layer's own width.
        const layer = el.parentElement!
        drag.current = { x: event.clientX, y: event.clientY, right: at.right, bottom: at.bottom, scale: 1200 / layer.clientWidth }
      }}
      onPointerMove={(event: PointerEvent) => {
        const d = drag.current
        if (!d) return
        setAt({ right: d.right - (event.clientX - d.x) * d.scale, bottom: d.bottom - (event.clientY - d.y) * d.scale })
      }}
      onPointerUp={() => (drag.current = null)}
    >
      <img src={props.url} alt="" class="block size-full" draggable="false" />
      <button
        type="button"
        aria-label="Close the pinned capture"
        title="Close"
        onPointerDown={(event: PointerEvent) => event.stopPropagation()}
        onClick={props.onClose}
        class="absolute grid place-items-center rounded-full border-[0.5px] border-white/20 bg-[rgb(31_33_38/0.8)] text-white opacity-0 transition-opacity group-hover/float:opacity-100 focus-visible:opacity-100"
        style={{ top: pt(6), right: pt(6), width: pt(CONTROL_SIDE), height: pt(CONTROL_SIDE) }}
      >
        <span aria-hidden="true" class="sf-symbol" style={symbolStyle(CARD_SYMBOLS.close, pt(CONTROL_SIDE))} />
      </button>
    </div>
  )
}
