// "What do you think?": a comment form for the coming-soon page. The message
// is required and the email optional; client/feedback.ts posts it to the
// Worker, which checks the Turnstile token before storing anything.
import { MAX_EMAIL, MAX_MESSAGE } from '../feedback'
import { container, sectionTitle } from './sections'

const TURNSTILE_SCRIPT = 'https://challenges.cloudflare.com/turnstile/v0/api.js'

const field =
  'w-full rounded-2xl border border-rule bg-paper/70 px-4 py-3 text-[16px] text-graphite shadow-glass outline-none transition-colors placeholder:text-muted/70 focus:border-ink-blue'

/** The form, or nothing while no Turnstile site key is configured. */
export function Feedback({ siteKey }: { siteKey: string }) {
  if (!siteKey) return null
  return (
    <section id="feedback" aria-labelledby="feedback-title" class={`${container} scroll-mt-20 pb-20 md:pb-28`}>
      <div class="grid gap-10 md:grid-cols-[1fr_2fr]">
        <div data-reveal>
          <h2 id="feedback-title" class={sectionTitle}>
            What do you think?
          </h2>
          <p class="mt-3 max-w-[30ch] text-[17px] leading-relaxed text-muted">
            Stare is still in the works. Tell me what you would use it for, what is missing, or whether you would
            install it at all.
          </p>
        </div>
        <form data-feedback data-reveal style={{ '--delay': '120ms' }} class="flex flex-col gap-5">
          <label class="flex flex-col gap-2">
            <span class="text-[15px] font-semibold">Your thoughts</span>
            <textarea
              name="message"
              required
              maxlength={MAX_MESSAGE}
              rows={5}
              placeholder="I would use it to…"
              class={`${field} resize-y`}
            />
          </label>
          <label class="flex flex-col gap-2">
            <span class="text-[15px] font-semibold">
              Email <span class="font-normal text-muted">(optional, only if you want a reply)</span>
            </span>
            <input type="email" name="email" maxlength={MAX_EMAIL} autocomplete="email" placeholder="you@example.com" class={field} />
          </label>
          <div class="cf-turnstile" data-sitekey={siteKey} data-theme="light" />
          <div class="flex flex-wrap items-center gap-x-5 gap-y-3">
            <button
              type="submit"
              class="inline-flex h-12 items-center rounded-full bg-graphite px-6 text-[15px] font-semibold text-paper shadow-toolbar transition-colors hover:bg-graphite/90 disabled:cursor-wait disabled:opacity-60"
            >
              Send
            </button>
            <p data-feedback-status role="status" aria-live="polite" class="text-[15px] text-muted" />
          </div>
          <p class="text-[13px] leading-relaxed text-muted">
            Only your message, and your email if you add one, are stored. They are used to read your feedback and,
            if you asked, to reply. Nothing is shared.
          </p>
        </form>
      </div>
      <script src={TURNSTILE_SCRIPT} async defer />
    </section>
  )
}
