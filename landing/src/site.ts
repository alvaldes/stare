/** Facts about the product shared by every section of the landing. */
export const site = {
  name: 'Stare',
  description:
    'Stare is an open-source macOS menu bar app. Draw over any app, capture the screen with your marks, and paste the image anywhere.',
  /** GitHub repository that hosts the source and the release downloads. */
  repo: 'alvaldes/stare',
  minimumMacOS: 'macOS 26',
  /** Installs the cask from alvaldes/homebrew-tap (Scripts/release.sh keeps it current). */
  brewInstall: 'brew install --cask alvaldes/tap/stare',
  /** The demo on YouTube (youtu.be/OJK-qtUS_uY); it premieres on the release day. */
  demoVideoId: 'OJK-qtUS_uY',
  /** When the first release goes out: Tuesday 15 December 2026, 9:00 PST. */
  releaseAt: '2026-12-15T17:00:00Z',
  /** Production address of the landing; link previews need absolute URLs. */
  url: 'https://stare.alvaldes.workers.dev',
  /** Cloudflare Web Analytics site token; empty leaves the beacon out. */
  analyticsToken: '3c7e8c737395417cba5fd07f8f9171e8',
  /** Cloudflare Turnstile site key; empty leaves the feedback form out. */
  turnstileSiteKey: '0x4AAAAAAGXskXiVvYIOAQLY',
} as const

/** Cloudflare's always-passing Turnstile test key, so the form works in dev. */
const TURNSTILE_TEST_KEY = '1x00000000000000000000AA'

/** The site key the page renders: the test key while developing. */
export const turnstileSiteKey: string = import.meta.env.DEV ? TURNSTILE_TEST_KEY : site.turnstileSiteKey

export const repoUrl = `https://github.com/${site.repo}`
export const releasesUrl = `${repoUrl}/releases/latest`
export const latestReleaseApi = `https://api.github.com/repos/${site.repo}/releases/latest`

/** The link-preview image. Bump `v` when the image changes: X, LinkedIn and chat apps cache a preview by its URL for days. */
export const ogImageUrl = `${site.url}/og.png?v=1`
