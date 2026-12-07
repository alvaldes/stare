// The creator "marks up" his own URL with Stare: a red ring around the domain
// in the demo's Safari bar, a stroke out of the pretend Mac, and a comment
// bubble that types itself and links to the portfolio. The ring and stroke are
// drawn by client/creatorNote.ts, which measures where the URL sits; the
// bubble is a plain link, so it works without JavaScript.
import { withoutEmoji } from '../demo/text'
import { PORTFOLIO_HOST, PORTFOLIO_URL } from './DemoScreen'

// The note always sits above the demo: beside the title from 1024px, between
// the intro and the screen on tablets, and beside the intro text on phones.
// The line break is kept on screen (whitespace-pre-line) and typed like any
// other character; screen readers get the sentence on one line.
export const CREATOR_MESSAGE = "Hey there 👋🏻\nStare's creator here. Come check out my other projects!"

export function CreatorNote() {
  return (
    <>
      {/* Ring and connector, laid over the whole section at every width. */}
      <svg
        id="creator-ink"
        aria-hidden="true"
        class="pointer-events-none absolute inset-0 z-20 h-full w-full overflow-visible"
        fill="none"
        stroke="var(--color-ink-red)"
        stroke-linecap="round"
        stroke-linejoin="round"
      >
        <path id="creator-ring" pathLength="1" stroke-dasharray="1" stroke-dashoffset="1" stroke-width="3" />
        <path id="creator-line" pathLength="1" stroke-dasharray="1" stroke-dashoffset="1" stroke-width="3" />
      </svg>

      <a
        id="creator-note"
        href={PORTFOLIO_URL}
        target="_blank"
        rel="noopener"
        aria-label={`${withoutEmoji(CREATOR_MESSAGE)} Visit ${PORTFOLIO_HOST}, opens in a new tab`}
        class="group/note relative z-30 col-start-2 row-start-2 mt-3 mb-8 flex w-full flex-col gap-1.5 rounded-2xl rounded-bl-md border border-white/80 bg-paper/80 p-2.5 font-mac sm:mt-0 sm:mb-10 sm:ml-auto sm:max-w-[340px] sm:gap-3 sm:rounded-3xl sm:rounded-bl-md sm:p-4 shadow-glass backdrop-blur-xl transition-transform hover:-translate-y-0.5 lg:absolute lg:top-4 lg:right-8 lg:mb-0 xl:max-w-[440px]"
      >
        <span class="flex items-center gap-2 sm:gap-3">
          {/* Head-and-shoulders crop of the portfolio's own photo (portfolio/src/assets/images/angel.webp). */}
          <img
            src="/creator.jpg"
            alt=""
            width="40"
            height="40"
            loading="lazy"
            class="size-7 shrink-0 rounded-full object-cover ring-2 ring-white sm:size-10"
          />
          <span class="flex flex-col">
            <span class="text-[12px] font-semibold text-graphite sm:text-[14px]">Angel Valdés</span>
            <span class="text-[10px] text-muted sm:text-[12px]">Software Engineer</span>
          </span>
          <span class="ml-auto hidden text-[11px] text-muted sm:inline">now</span>
        </span>
        {/* The full text is here for no-JS and screen readers; the client
            retypes it letter by letter when the note appears. */}
        <span id="creator-text" class="min-h-[2.6em] whitespace-pre-line text-[13px] leading-snug text-graphite sm:text-[15px]">
          {CREATOR_MESSAGE}
        </span>
        <span class="inline-flex items-center gap-1.5 self-start rounded-full bg-graphite px-2 py-1 text-[11px] font-semibold whitespace-nowrap sm:px-3 sm:py-1.5 sm:text-[13px] text-paper transition-colors group-hover/note:bg-ink-blue">
          {/* Phones drop "Visit" so the button keeps to one line in the narrow bubble. */}
          <span class="hidden sm:inline">Visit </span>
          {PORTFOLIO_HOST}
          <svg aria-hidden="true" viewBox="0 0 24 24" width="13" height="13" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round">
            <path d="M7 17L17 7M9 7h8v8" />
          </svg>
        </span>
      </a>
    </>
  )
}
