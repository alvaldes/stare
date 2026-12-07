import { toSSG } from 'hono/ssg'
import { describe, expect, it } from 'vitest'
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

    expect(html).toContain('<meta property="og:image" content="https://stare.alvaldes.workers.dev/og.png"/>')
    expect(html).toContain('<meta property="og:image:width" content="1200"/>')
    expect(html).toContain('<meta property="og:image:height" content="630"/>')
    expect(html).toContain('<meta property="og:url" content="https://stare.alvaldes.workers.dev/"/>')
    expect(html).toContain('<meta name="twitter:card" content="summary_large_image"/>')
    expect(html).toContain('<meta name="twitter:image" content="https://stare.alvaldes.workers.dev/og.png"/>')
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
})
