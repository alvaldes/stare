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
      class={`${container} scroll-mt-20 py-20 md:py-28 lg:grid lg:grid-cols-[minmax(0,1fr)_minmax(0,760px)] lg:items-center lg:gap-14`}
    >
      <div data-reveal class="max-w-[36rem] lg:max-w-none">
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
        class="relative mt-10 aspect-video w-full overflow-hidden rounded-2xl bg-graphite shadow-glass lg:mt-0"
      >
        <button
          type="button"
          data-video-play={site.demoVideoId}
          aria-label="Play the Stare demo (YouTube)"
          class="group absolute inset-0 size-full cursor-pointer"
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
            class="absolute bottom-2.5 left-2.5 inline-flex items-center gap-1.5 rounded-full bg-graphite/90 py-1 pr-2.5 pl-2 text-[12px] font-semibold text-paper shadow-lg transition-transform group-hover:scale-105 group-focus-visible:scale-105 sm:bottom-4 sm:left-4 sm:gap-2 sm:py-2 sm:pr-4 sm:pl-3 sm:text-[15px]"
          >
            <svg viewBox="0 0 24 24" fill="currentColor" class="size-3.5 sm:size-[18px]">
              <path d="M8 5.5v13l10.5-6.5z" />
            </svg>
            Watch the demo
            <span class="font-normal text-paper/60">2:55</span>
          </span>
        </button>
      </div>
    </section>
  )
}
