import { toSSG } from 'hono/ssg'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import app from './index'

/** Minimal in-memory file system with the two calls toSSG makes. */
function memoryFs() {
  const files = new Map<string, string>()
  return {
    files,
    fs: {
      async mkdir() {},
      async writeFile(path: string, data: string | Uint8Array) {
        files.set(path, typeof data === 'string' ? data : new TextDecoder().decode(data))
      },
    },
  }
}

describe('static prerender', () => {
  // A week before the release, so the page counts down whatever today is.
  beforeEach(() => {
    vi.useFakeTimers({ toFake: ['Date'] })
    vi.setSystemTime(new Date('2026-12-07T12:00:00Z'))
  })
  afterEach(() => vi.useRealTimers())

  it('renders the landing into index.html with the demo section', async () => {
    const { files, fs } = memoryFs()
    const result = await toSSG(app, fs, { dir: 'out' })

    expect(result.success).toBe(true)
    const html = files.get('out/index.html')
    expect(html).toBeDefined()
    expect(html).toContain('<title>Stare')
    expect(html).toContain('id="try"')
  })

  it('points link previews at the absolute og:image', async () => {
    const { files, fs } = memoryFs()
    await toSSG(app, fs, { dir: 'out' })
    const html = files.get('out/index.html') ?? ''

    expect(html).toContain('<meta property="og:image" content="https://stare.alvaldes.workers.dev/og.png?v=1"/>')
    expect(html).toContain('<meta property="og:image:width" content="1200"/>')
    expect(html).toContain('<meta property="og:image:height" content="630"/>')
    expect(html).toContain('<meta property="og:url" content="https://stare.alvaldes.workers.dev/"/>')
    expect(html).toContain('<meta name="twitter:card" content="summary_large_image"/>')
    expect(html).toContain('<meta name="twitter:image" content="https://stare.alvaldes.workers.dev/og.png?v=1"/>')
  })
  it("names the app's four redaction modes, not only pixelation", async () => {
    const { files, fs } = memoryFs()
    await toSSG(app, fs, { dir: 'out' })
    const html = files.get('out/index.html') ?? ''

    expect(html).toContain('pixelate, blur (smooth or secure) or black out')
  })
  it('renders the backdrop section, with its mount point for the live preview', async () => {
    const { files, fs } = memoryFs()
    await toSSG(app, fs, { dir: 'out' })
    const html = files.get('out/index.html') ?? ''

    expect(html).toContain('id="backdrop"')
    expect(html).toContain('id="backdrop-controls"')
    expect(html).toContain('A copy to the clipboard stays the plain capture.')
  })
  it("describes the editor's crop as the app now has it", async () => {
    const { files, fs } = memoryFs()
    await toSSG(app, fs, { dir: 'out' })
    const html = files.get('out/index.html') ?? ''

    expect(html).toContain('crop it to a preset or an exact size, turn or flip it')
    expect(html).toContain('Press C to start one.')
  })
  it('describes the whiteboard as the app now has it', async () => {
    const { files, fs } = memoryFs()
    await toSSG(app, fs, { dir: 'out' })
    const html = files.get('out/index.html') ?? ''

    expect(html).toContain('One board, on the display you open it from.')
    expect(html).toContain('It is still there after a quit or a restart.')
    expect(html).not.toContain('Blank pages over every app')
  })
  it('says the sheet covers one display, and the FAQ details match the app', async () => {
    const { files, fs } = memoryFs()
    await toSSG(app, fs, { dir: 'out' })
    const html = files.get('out/index.html') ?? ''

    expect(html).toContain('A clear sheet covers the display under your pointer, or the one you pick in Settings')
    expect(html).toContain('hover it to copy or save it')
    expect(html).toContain('Press ⌘⇧0, or the shortcut you set in Settings,')
    expect(html).toContain('Save (⌘S, yours to change) writes the edits back to it')
  })

  it('counts down to the release, dated in Pacific time until the browser localizes it', async () => {
    const { files, fs } = memoryFs()
    await toSSG(app, fs, { dir: 'out' })
    const html = files.get('out/index.html') ?? ''

    expect(html).toContain('data-countdown')
    expect(html).toContain('<time datetime="2026-12-15T17:00:00Z" data-release-label="">Tuesday, December 15 at 9:00 AM PST</time>')
    // Dashes until the client fills in the digits, never a stale count.
    expect(html).toMatch(/data-unit="seconds"[^>]*><span class="countdown-slot">–<\/span><span class="countdown-slot">–<\/span>/)
    // The download section says when, until a release replaces it with the version.
    expect(html).toMatch(/<p data-download-version[^>]*>Out <time datetime="2026-12-15T17:00:00Z"/)
  })

  it('before the release: a notify button, the countdown and the pill saying it is in development', async () => {
    const { files, fs } = memoryFs()
    await toSSG(app, fs, { dir: 'out' })
    const html = files.get('out/index.html') ?? ''

    expect(html).toMatch(/data-download-label[^>]*>Get notified</)
    expect(html).toContain('title="Watch the repository on GitHub (Watch → Custom → Releases) to hear when Stare is out."')
    expect(html).not.toContain('aria-disabled')
    expect(html).not.toContain('Stare has not been released yet')
    expect(html).toMatch(/data-release-status=""[^>]*>In development</)
  })

  it('after the release: no countdown, no date to wait for, and the pill says it is out', async () => {
    vi.setSystemTime(new Date('2026-12-15T17:00:00Z'))
    const { files, fs } = memoryFs()
    await toSSG(app, fs, { dir: 'out' })
    const html = files.get('out/index.html') ?? ''

    expect(html).not.toContain('data-countdown')
    expect(html).not.toContain('data-release-label')
    expect(html).toMatch(/data-release-status=""[^>]*>Out now</)
  })

  it('gives phones and tablets a smaller copy of the hero scene in place of the arrow', async () => {
    const { files, fs } = memoryFs()
    await toSSG(app, fs, { dir: 'out' })
    const html = files.get('out/index.html') ?? ''

    expect(html.match(/class="hero-scene /g)).toHaveLength(2)
    expect(html).toMatch(/class="hero-scene [^"]*lg:hidden/)
    expect(html).not.toContain('M28 34c62-26 150-22 196 28')
  })

  it('keeps the Homebrew command, with its copy button, hidden in the hero and the download section until the release', async () => {
    const { files, fs } = memoryFs()
    await toSSG(app, fs, { dir: 'out' })
    const html = files.get('out/index.html') ?? ''

    expect(html.match(/data-brew=""/g)).toHaveLength(2)
    expect(html.match(/data-brew="" hidden=""/g)).toHaveLength(2)
    expect(html).toContain('brew install --cask alvaldes/tap/stare</code>')
    expect(html).toContain('data-copy="brew install --cask alvaldes/tap/stare"')
    expect(html).toContain('aria-label="Copy the Homebrew command"')
  })

  it('keeps the demo video section hidden until the release (the video premieres the same day)', async () => {
    const { files, fs } = memoryFs()
    await toSSG(app, fs, { dir: 'out' })
    const html = files.get('out/index.html') ?? ''

    expect(html).toMatch(/<section id="watch" data-video="" hidden=""/)
  })

  it('shows the demo video once the release is out, as a poster that loads nothing from YouTube until played', async () => {
    vi.setSystemTime(new Date('2026-12-15T17:00:00Z'))
    const { files, fs } = memoryFs()
    await toSSG(app, fs, { dir: 'out' })
    const html = files.get('out/index.html') ?? ''

    expect(html).toMatch(/<section id="watch" data-video=""(?! hidden)/)
    expect(html).toContain('data-video-play="OJK-qtUS_uY"')
    expect(html).toContain('src="/demo-poster.webp"')
    expect(html).not.toContain('<iframe src="https://www.youtube')
    expect(html).not.toContain('i.ytimg.com')
  })

  it('shows the Homebrew command once the release is out', async () => {
    vi.setSystemTime(new Date('2026-12-15T17:00:00Z'))
    const { files, fs } = memoryFs()
    await toSSG(app, fs, { dir: 'out' })
    const html = files.get('out/index.html') ?? ''

    expect(html.match(/data-brew=""/g)).toHaveLength(2)
    expect(html).not.toMatch(/data-brew="" hidden/)
  })
})
