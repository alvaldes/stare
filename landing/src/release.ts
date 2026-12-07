// Turns GitHub's "latest release" response into the download the page offers,
// and says what the download buttons show before and after there is one.
import { repoUrl } from './site'

export interface Download {
  href: string
  version: string
}

interface ReleaseAsset {
  name: string
  browser_download_url: string
}

interface Release {
  tag_name: string
  html_url: string
  assets: ReleaseAsset[]
}

function isRelease(value: unknown): value is Release {
  if (typeof value !== 'object' || value === null) return false
  const v = value as Partial<Release>
  return typeof v.tag_name === 'string' && typeof v.html_url === 'string' && Array.isArray(v.assets)
}

/** The disk image if there is one, else an archive, else the release page. */
export function pickDownload(release: unknown): Download | null {
  if (!isRelease(release)) return null
  const byExtension = (ext: string) => release.assets.find((a) => a.name.toLowerCase().endsWith(ext))
  const asset = byExtension('.dmg') ?? byExtension('.zip')
  return { href: asset?.browser_download_url ?? release.html_url, version: release.tag_name }
}

/** The buttons' icons: a bell to be notified, then the download arrow. */
export const BUTTON_ICONS = {
  bell: 'M6.5 16.5v-5a5.5 5.5 0 0 1 11 0v5l1.5 2h-14zM10 20.5a2.2 2.2 0 0 0 4 0',
  download: 'M12 4v11M7.5 10.5L12 15l4.5-4.5M5 19.5h14',
} as const

export type ButtonState = { href: string; label: string; title: string; icon: string }

/** Before a release: watch the repository to hear of it. After: the download itself. */
export function downloadButton(download: Download | null): ButtonState {
  if (!download) {
    return {
      href: repoUrl,
      label: 'Get notified',
      title: 'Watch the repository on GitHub (Watch → Custom → Releases) to hear when Stare is out.',
      icon: BUTTON_ICONS.bell,
    }
  }
  return {
    href: download.href,
    label: 'Download for Mac',
    title: `Download Stare ${download.version.replace(/^v/, '')} for macOS.`,
    icon: BUTTON_ICONS.download,
  }
}
