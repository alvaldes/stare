// The capture backdrop: the background, frame and shadow a saved capture
// carries. The server renders the copy; client/backdrop.tsx mounts the
// controls and the live preview into #backdrop-controls.
import { container, sectionTitle } from './sections'

export function BackdropSection() {
  return (
    <section id="backdrop" aria-labelledby="backdrop-title" class={`${container} scroll-mt-20 py-20 md:py-28`}>
      <div data-reveal class="max-w-[40rem]">
        <h2 id="backdrop-title" class={sectionTitle}>
          Give it a background before you share it
        </h2>
        <p class="mt-3 text-[17px] leading-relaxed text-muted">
          Set a backdrop in the editor, or once in Settings so every saved capture starts with it: a gradient, a colour, a
          wallpaper or a blur of the capture itself, with padding, a soft shadow and a fixed ratio. A copy to the clipboard
          stays the plain capture. Try it on this one.
        </p>
      </div>
      <div id="backdrop-controls" data-reveal style={{ '--delay': '120ms' }} class="mt-10 min-h-[420px]">
        <noscript>
          <p class="text-muted">Turn on JavaScript to try the backdrop on this page.</p>
        </noscript>
      </div>
    </section>
  )
}
