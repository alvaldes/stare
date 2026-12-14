// Download buttons render as "Get notified", pointing at the repository.
// Once GitHub has a release, they turn into real download links. The request
// goes from the visitor's browser straight to GitHub, so it costs nothing on
// Cloudflare. The launched preview skips the request and uses a stand-in.
import { PREVIEW_DOWNLOAD, previewLaunched } from '../launch'
import { downloadButton, pickDownload, type Download } from '../release'
import { latestReleaseApi } from '../site'

async function latestRelease(): Promise<Download | null> {
  if (previewLaunched) return PREVIEW_DOWNLOAD
  try {
    const response = await fetch(latestReleaseApi, { headers: { Accept: 'application/vnd.github+json' } })
    if (!response.ok) return null
    return pickDownload(await response.json())
  } catch {
    return null
  }
}

export async function enableDownloads(): Promise<void> {
  if (document.querySelectorAll('[data-download]').length === 0) return
  const download = await latestRelease()
  if (download) showRelease(download)
}

/** Everything on the page that changes once a release exists. */
function showRelease(download: Download): void {
  const state = downloadButton(download)
  for (const button of document.querySelectorAll<HTMLAnchorElement>('[data-download]')) {
    button.href = state.href
    button.title = state.title
    button.dataset.available = ''
    const label = button.querySelector('[data-download-label]')
    if (label) label.textContent = state.label
    button.querySelector('[data-download-icon]')?.setAttribute('d', state.icon)
  }
  // A release is out, so there is nothing left to count down to.
  for (const countdown of document.querySelectorAll<HTMLElement>('[data-countdown]')) countdown.hidden = true
  for (const brew of document.querySelectorAll<HTMLElement>('[data-brew]')) brew.hidden = false
  for (const video of document.querySelectorAll<HTMLElement>('[data-video]')) video.hidden = false
  for (const status of document.querySelectorAll('[data-release-status]')) status.textContent = 'Out now'
  for (const nav of document.querySelectorAll('[data-download-nav]')) nav.textContent = 'Download'
  for (const note of document.querySelectorAll('[data-download-version]')) {
    note.textContent = `Version ${download.version.replace(/^v/, '')}`
  }
}
