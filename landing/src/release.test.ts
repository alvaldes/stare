import { describe, expect, it } from 'vitest'
import { BUTTON_ICONS, downloadButton, pickDownload } from './release'

const asset = (name: string) => ({ name, browser_download_url: `https://github.com/dl/${name}` })

describe('pickDownload', () => {
  it('prefers the .dmg asset of the latest release', () => {
    const release = {
      tag_name: 'v0.1.0',
      html_url: 'https://github.com/alvaldes/stare/releases/tag/v0.1.0',
      assets: [asset('Stare-0.1.0.zip'), asset('Stare-0.1.0.dmg')],
    }
    expect(pickDownload(release)).toEqual({ href: 'https://github.com/dl/Stare-0.1.0.dmg', version: 'v0.1.0' })
  })

  it('falls back to a .zip, then to the release page', () => {
    const zipOnly = { tag_name: 'v0.2.0', html_url: 'https://x/rel', assets: [asset('Stare.zip'), asset('notes.txt')] }
    expect(pickDownload(zipOnly)?.href).toBe('https://github.com/dl/Stare.zip')

    const noAssets = { tag_name: 'v0.3.0', html_url: 'https://x/rel', assets: [] }
    expect(pickDownload(noAssets)).toEqual({ href: 'https://x/rel', version: 'v0.3.0' })
  })

  it('returns null for anything that is not a release', () => {
    expect(pickDownload({ message: 'Not Found' })).toBeNull()
    expect(pickDownload(null)).toBeNull()
  })
})

describe('the download button, before and after the release', () => {
  it('asks to be notified on GitHub while there is no release', () => {
    const state = downloadButton(null)
    expect(state.href).toBe('https://github.com/alvaldes/stare')
    expect(state.label).toBe('Get notified')
    expect(state.title).toBe('Watch the repository on GitHub (Watch → Custom → Releases) to hear when Stare is out.')
    expect(state.icon).toBe(BUTTON_ICONS.bell)
  })

  it('downloads the release once there is one, and says so in its tooltip', () => {
    const state = downloadButton({ href: 'https://github.com/dl/Stare-0.5.0.dmg', version: 'v0.5.0' })
    expect(state).toEqual({
      href: 'https://github.com/dl/Stare-0.5.0.dmg',
      label: 'Download for Mac',
      title: 'Download Stare 0.5.0 for macOS.',
      icon: BUTTON_ICONS.download,
    })
    expect(state.title).not.toContain('not been released')
  })
})
