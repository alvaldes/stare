// The demo video on YouTube. Hidden until the release is out (the video premieres
// the same day); client/download.ts shows it once a release exists. It renders as a
// local poster with a play button: client/video.ts swaps in the YouTube player only
// when the visitor clicks, so the page loads nothing from YouTube until then.
import { isReleased } from '../launch'
import { site } from '../site'
import { container, sectionTitle } from './sections'

export function DemoVideo() {
  return (
    <section
      id="watch"
      data-video=""
      hidden={!isReleased()}
      aria-labelledby="watch-title"
      class={`${container} scroll-mt-20 py-20 md:py-28`}
    >
      <div data-reveal class="max-w-[36rem]">
        <h2 id="watch-title" class={sectionTitle}>
          See it in three minutes
        </h2>
        <p class="mt-3 text-[17px] leading-relaxed text-muted">
          A tour of every tool, from the first key to the paste.
        </p>
      </div>
      <div
        data-reveal
        style={{ '--delay': '120ms' }}
        class="relative mt-10 aspect-video overflow-hidden rounded-2xl bg-graphite shadow-glass"
      >
        <button
          type="button"
          data-video-play={site.demoVideoId}
          aria-label="Play the Stare demo (YouTube)"
          class="group absolute inset-0 grid size-full cursor-pointer place-items-center"
        >
          <img
            src="/demo-poster.webp"
            alt=""
            width="1280"
            height="720"
            loading="lazy"
            decoding="async"
            class="absolute inset-0 size-full object-cover"
          />
          <span
            aria-hidden="true"
            class="relative grid size-18 place-items-center rounded-full bg-graphite/85 text-paper shadow-lg transition-transform group-hover:scale-110 group-focus-visible:scale-110"
          >
            <svg viewBox="0 0 24 24" width="30" height="30" fill="currentColor">
              <path d="M8 5.5v13l10.5-6.5z" />
            </svg>
          </span>
        </button>
      </div>
    </section>
  )
}
