// Whether the release is out, by the clock or by the launched preview.
import { timeLeft } from './countdown'
import type { Download } from './release'
import { releasesUrl, site } from './site'

/**
 * Dev only: `VITE_PREVIEW_LAUNCHED=1` (mise run landing:launched) shows the
 * page as it will look once the release is out. A production build never
 * reads it.
 */
export const previewLaunched: boolean = import.meta.env.DEV && import.meta.env.VITE_PREVIEW_LAUNCHED === '1'

export const releaseAt = new Date(site.releaseAt)

/** The page's clock: a minute past the release in the launched preview. */
export function now(): Date {
  return previewLaunched ? new Date(releaseAt.getTime() + 60_000) : new Date()
}

export function isReleased(at: Date = now()): boolean {
  return timeLeft(releaseAt, at) === null
}

/** The download the launched preview offers: the newest CHANGELOG version, on the releases page. */
export const PREVIEW_DOWNLOAD: Download = { href: releasesUrl, version: 'v0.5.0' }
