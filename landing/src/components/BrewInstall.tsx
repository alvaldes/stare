import { isReleased } from '../launch'
import { site } from '../site'

/** Clipboard, then a tick once copied (client/copy.ts swaps them). */
const COPY_ICON = 'M9 9.5h9.5v10H9zM6 15.5H5.5v-11h10V5'
const COPIED_ICON = 'M5 12.5l4.5 4.5L19 7.5'

/**
 * The Homebrew command with a copy button. Hidden until the release is out
 * (the cask points at a release that does not exist yet); client/download.ts
 * shows it once one does, and a page rendered after the moment shows it.
 */
export function BrewInstall({ tone = 'light' }: { tone?: 'light' | 'dark' }) {
  const dark = tone === 'dark'
  return (
    <div data-brew="" hidden={!isReleased()} class="relative mt-6 max-w-full">
      <p class={`text-[13px] ${dark ? 'text-paper/60' : 'text-muted'}`}>Or install it with Homebrew</p>
      <div
        class={`mt-2 inline-flex max-w-full items-center gap-1 rounded-xl border py-1 pr-1 pl-3.5 ${
          dark ? 'border-paper/15 bg-paper/8 text-paper' : 'border-white/80 bg-paper/60 text-graphite shadow-glass backdrop-blur-sm'
        }`}
      >
        <code class="min-w-0 overflow-x-auto font-mono text-[12px] whitespace-nowrap min-[400px]:text-[13.5px] sm:text-[14px]">
          <span aria-hidden="true" class={`hidden select-none min-[400px]:inline ${dark ? 'text-paper/45' : 'text-muted'}`}>
            ${' '}
          </span>
          {site.brewInstall}
        </code>
        <button
          type="button"
          data-copy={site.brewInstall}
          aria-label="Copy the Homebrew command"
          title="Copy"
          class={`grid size-8 shrink-0 place-items-center rounded-lg transition-colors ${
            dark ? 'text-paper/70 hover:bg-paper/12 hover:text-paper' : 'text-muted hover:bg-graphite/6 hover:text-graphite'
          }`}
        >
          <svg aria-hidden="true" viewBox="0 0 24 24" width="17" height="17" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round">
            <path data-copy-icon d={COPY_ICON} data-copied-d={COPIED_ICON} />
          </svg>
        </button>
        <span data-copy-status role="status" class="sr-only" />
      </div>
    </div>
  )
}
