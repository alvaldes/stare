/** @jsxImportSource hono/jsx/dom */
// The capture backdrop on the landing: pick a background, a ratio, where the
// capture sits, the padding and the shadow, and the preview recomposes the way
// CaptureBackdrop composes a saved capture (demo/backdrop.ts holds the math).
// Every change animates, except under Reduce Motion.
import { useState } from 'hono/jsx'
import { render } from 'hono/jsx/dom'
import {
  ALIGNMENTS,
  type AlignmentId,
  BACKDROP_GRADIENTS,
  BACKDROP_RATIOS,
  type BackdropRatio,
  backdropLayout,
  meshBackground,
} from '../demo/backdrop'

/** The pretend capture, in its own pixels. */
const CAPTURE = { width: 640, height: 400 }
const BLUR = -1
const PADDING = { min: 0, max: 128, step: 8 }

export function mountBackdrop(controls: HTMLElement): void {
  render(<Backdrop />, controls)
}

function Backdrop() {
  // A fresh install's look: Auto, centred, a soft shadow. The gradient is the library's first.
  const [background, setBackground] = useState(0)
  const [ratio, setRatio] = useState<BackdropRatio>('auto')
  const [alignment, setAlignment] = useState<AlignmentId>('center')
  const [padding, setPadding] = useState(64)
  const [shadow, setShadow] = useState(true)

  const layout = backdropLayout(CAPTURE, padding, ratio, alignment)
  const aspect = layout.canvas.width / layout.canvas.height
  // The pretend capture sits inside Auto's 1:3–3:1 limit, so only a fixed ratio leaves room.
  const hasSlack = ratio !== 'auto'
  const chip = (active: boolean) =>
    `rounded-full px-3 py-1.5 text-[13px] font-semibold transition-colors ${
      active ? 'bg-graphite text-paper' : 'bg-paper text-graphite ring-1 ring-rule hover:ring-graphite/40'
    }`
  const motion = 'motion-safe:transition-all motion-safe:duration-500 motion-safe:ease-[cubic-bezier(0.22,1,0.36,1)]'

  return (
    <div class="grid items-stretch gap-6 lg:grid-cols-[minmax(0,1.25fr)_minmax(0,1fr)]">
      {/* The preview: a dark desk with the editor's transparency checks, the frame fitted inside. */}
      <div
        class="relative grid h-[340px] place-items-center overflow-hidden rounded-3xl bg-chrome p-6 shadow-card sm:h-[440px] lg:order-2"
        style={{
          'container-type': 'size',
          background: 'repeating-conic-gradient(#2a2d37 0 25%, #23262f 0 50%) 0 0 / 22px 22px',
        }}
      >
        <div
          role="img"
          aria-label={`A capture on a ${background === BLUR ? 'blur of itself' : BACKDROP_GRADIENTS[background].name.toLowerCase() + ' gradient'}, ratio ${ratio === 'auto' ? 'Auto' : ratio}, ${padding} px of padding${shadow ? ', with a shadow' : ''}`}
          class={`relative overflow-hidden rounded-[2.2cqmin] ${motion}`}
          style={{
            width: `min(100cqw, calc(100cqh * ${aspect}))`,
            'aspect-ratio': String(aspect),
            'container-type': 'size',
          }}
        >
          {/* Every background stays mounted, so a change crossfades. */}
          {BACKDROP_GRADIENTS.map((gradient, index) => (
            <div
              aria-hidden="true"
              class="absolute inset-0 motion-safe:transition-opacity motion-safe:duration-500"
              style={{ background: meshBackground(gradient), opacity: background === index ? '1' : '0' }}
            />
          ))}
          <div
            aria-hidden="true"
            class="absolute inset-0 motion-safe:transition-opacity motion-safe:duration-500"
            style={{ opacity: background === BLUR ? '1' : '0' }}
          >
            <CaptureMock class="absolute inset-0 size-full scale-125 blur-[5cqmin] saturate-150" />
          </div>

          <div
            class={`absolute overflow-hidden rounded-[1.6cqmin] ${motion}`}
            style={{
              left: `${layout.x * 100}%`,
              top: `${layout.y * 100}%`,
              width: `${layout.width * 100}%`,
              height: `${layout.height * 100}%`,
              'box-shadow': shadow ? '0 3cqmin 7cqmin -1cqmin rgb(10 12 24 / 0.5), 0 0.6cqmin 1.6cqmin rgb(10 12 24 / 0.25)' : 'none',
            }}
          >
            <CaptureMock class="size-full" />
          </div>
        </div>
      </div>

      <fieldset class="flex flex-col gap-5 rounded-3xl border border-white/80 bg-paper/60 p-5 shadow-glass backdrop-blur-sm lg:order-1">
        <legend class="sr-only">Backdrop settings</legend>

        <div class="flex flex-col gap-2">
          <span class="text-[14px] text-muted">Background</span>
          <div class="flex flex-wrap gap-2">
            {BACKDROP_GRADIENTS.map((gradient, index) => (
              <button
                type="button"
                aria-label={`${gradient.name} gradient`}
                aria-pressed={String(background === index)}
                onClick={() => setBackground(index)}
                class={`size-9 rounded-xl transition-transform ${
                  background === index ? 'scale-110 ring-2 ring-graphite ring-offset-2' : 'ring-1 ring-graphite/15 hover:scale-105'
                }`}
                style={{ background: meshBackground(gradient, 36) }}
              />
            ))}
            <button
              type="button"
              aria-pressed={String(background === BLUR)}
              onClick={() => setBackground(BLUR)}
              class={`${chip(background === BLUR)} h-9`}
            >
              Its own blur
            </button>
          </div>
        </div>

        <div class="flex flex-col gap-2">
          <span class="text-[14px] text-muted">Ratio</span>
          <div class="flex flex-wrap gap-2">
            {BACKDROP_RATIOS.map((option) => (
              <button type="button" aria-pressed={String(ratio === option)} onClick={() => setRatio(option)} class={chip(ratio === option)}>
                {option === 'auto' ? 'Auto' : option}
              </button>
            ))}
          </div>
        </div>

        <div class="flex flex-wrap items-start gap-x-8 gap-y-5">
          <div class="flex flex-col gap-2">
            <span id="backdrop-position" class="text-[14px] text-muted">
              Position
            </span>
            <div role="group" aria-labelledby="backdrop-position" class="grid w-fit grid-cols-3 gap-1 rounded-xl bg-paper p-1.5 ring-1 ring-rule">
              {ALIGNMENTS.map((place) => (
                <button
                  type="button"
                  aria-label={place.name}
                  aria-pressed={String(alignment === place.id)}
                  onClick={() => setAlignment(place.id)}
                  class={`grid size-7 place-items-center rounded-md transition-colors ${
                    alignment === place.id ? 'bg-graphite' : 'hover:bg-graphite/8'
                  }`}
                >
                  <span class={`size-2 rounded-full ${alignment === place.id ? 'bg-paper' : 'bg-graphite/30'}`} />
                </button>
              ))}
            </div>
            <span class="max-w-[16rem] text-[13px] text-muted">
              {hasSlack ? 'Where the capture sits when the ratio leaves room.' : 'Auto follows the capture, so pick a ratio to leave room.'}
            </span>
          </div>

          <div class="flex min-w-[12rem] flex-1 flex-col gap-2">
            <label for="backdrop-padding" class="flex justify-between text-[14px] text-muted">
              <span>Padding</span>
              <span class="font-semibold text-graphite tabular-nums">{padding} px</span>
            </label>
            <input
              id="backdrop-padding"
              type="range"
              min={PADDING.min}
              max={PADDING.max}
              step={PADDING.step}
              value={padding}
              onInput={(event: Event) => setPadding(Number((event.target as HTMLInputElement).value))}
              class="accent-graphite"
            />
            <div class="mt-1 flex items-center gap-2">
              <span class="text-[14px] text-muted">Shadow</span>
              <button type="button" aria-pressed={String(shadow)} onClick={() => setShadow((value) => !value)} class={chip(shadow)}>
                {shadow ? 'Soft shadow' : 'No shadow'}
              </button>
            </div>
          </div>
        </div>
      </fieldset>
    </div>
  )
}

/** A marked-up capture: a release checklist with a red arrow and a numbered step, as Stare draws them. */
function CaptureMock({ class: className }: { class?: string }) {
  return (
    <svg aria-hidden="true" viewBox="0 0 640 400" preserveAspectRatio="xMidYMid slice" class={className}>
      <rect width="640" height="400" fill="#f6f7fa" />
      <rect width="640" height="40" fill="#e8ebf1" />
      <circle cx="22" cy="20" r="6" fill="#ff5f57" />
      <circle cx="42" cy="20" r="6" fill="#febc2e" />
      <circle cx="62" cy="20" r="6" fill="#28c840" />
      <rect x="250" y="14" width="140" height="12" rx="6" fill="#d3d9e3" />
      <rect x="0" y="40" width="150" height="360" fill="#eef0f5" />
      {[70, 100, 130, 160].map((y, i) => (
        <rect x="22" y={y} width={i === 1 ? 104 : 84} height="12" rx="6" fill={i === 1 ? '#007aff' : '#d3d9e3'} opacity={i === 1 ? 0.8 : 1} />
      ))}
      <rect x="180" y="70" width="230" height="20" rx="10" fill="#1c2030" />
      {[120, 170, 220, 270].map((y, i) => (
        <g>
          <rect x="180" y={y} width="420" height="38" rx="10" fill="#fff" stroke="#e1e5ec" />
          <circle cx="202" cy={y + 19} r="8" fill="none" stroke={i < 2 ? '#34c759' : '#c3cad6'} stroke-width="3" />
          <rect x="222" y={y + 13} width={[220, 180, 250, 150][i]} height="12" rx="6" fill="#c3cad6" />
        </g>
      ))}
      {/* Stare's marks: a rectangle around the third row, an arrow to it and step 1. */}
      <rect x="172" y="212" width="436" height="54" rx="8" fill="none" stroke="#ff3b30" stroke-width="5" />
      <path d="M560 360 C 540 320, 520 300, 500 274" fill="none" stroke="#ff3b30" stroke-width="6" stroke-linecap="round" />
      <path d="M486 286 L 498 270 L 514 282" fill="none" stroke="#ff3b30" stroke-width="6" stroke-linecap="round" stroke-linejoin="round" />
      <circle cx="580" cy="356" r="22" fill="#ff3b30" />
      <text x="580" y="364" text-anchor="middle" font-family="-apple-system, system-ui, sans-serif" font-size="24" font-weight="700" fill="#fff">
        1
      </text>
    </svg>
  )
}
