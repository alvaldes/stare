import { toSSG } from 'hono/ssg'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import app from './index'
import { releasesUrl, site } from './site'

/** The JSON-LD blocks of a page, parsed. */
function structuredData(html: string): Record<string, unknown>[] {
  const blocks = [...html.matchAll(/<script type="application\/ld\+json">([\s\S]*?)<\/script>/g)]
  return blocks.map(([, json]) => JSON.parse(json))
}

describe('search engines', () => {
  beforeEach(() => {
    vi.useFakeTimers({ toFake: ['Date'] })
    vi.setSystemTime(new Date('2026-12-07T12:00:00Z'))
  })
  afterEach(() => vi.useRealTimers())

  it('names the canonical address of the home page', async () => {
    const html = await (await app.request('/')).text()

    expect(html).toContain(`<link rel="canonical" href="${site.url}/"/>`)
  })

  it('gives the 404 page no canonical address and keeps it out of the index', async () => {
    const html = await (await app.request('/does/not/exist')).text()

    expect(html).not.toContain('rel="canonical"')
    expect(html).toContain('<meta name="robots" content="noindex"/>')
    expect(structuredData(html)).toEqual([])
  })

  it('describes the app as free macOS software with a download', async () => {
    const html = await (await app.request('/')).text()
    const [app_] = structuredData(html)

    expect(app_).toMatchObject({
      '@context': 'https://schema.org',
      '@type': 'SoftwareApplication',
      name: 'Stare',
      description: site.description,
      url: `${site.url}/`,
      image: `${site.url}/og.png?v=1`,
      operatingSystem: site.minimumMacOS,
      applicationCategory: 'DesignApplication',
      downloadUrl: releasesUrl,
      offers: { '@type': 'Offer', price: '0', priceCurrency: 'USD' },
    })
  })

  it('names the site and the page in link previews', async () => {
    const html = await (await app.request('/')).text()

    expect(html).toContain('<meta property="og:site_name" content="Stare"/>')
    expect(html).toContain('<meta name="twitter:title" content="Stare"/>')
    expect(html).toContain(`<meta name="twitter:description" content="${site.description}"/>`)
    expect(html).toContain('<link rel="apple-touch-icon" href="/apple-touch-icon.png"/>')
  })

  it('lets crawlers in and points them at the sitemap', async () => {
    const res = await app.request('/robots.txt')

    expect(res.status).toBe(200)
    expect(res.headers.get('content-type')).toContain('text/plain')
    expect(await res.text()).toBe(`User-agent: *\nAllow: /\n\nSitemap: ${site.url}/sitemap.xml\n`)
  })

  it('lists the home page in the sitemap', async () => {
    const res = await app.request('/sitemap.xml')

    expect(res.status).toBe(200)
    expect(res.headers.get('content-type')).toContain('application/xml')
    const xml = await res.text()
    expect(xml).toContain('<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">')
    expect(xml).toContain(`<url><loc>${site.url}/</loc></url>`)
    expect(xml.match(/<url>/g)).toHaveLength(1)
  })

  it('prerenders robots.txt and sitemap.xml as static files', async () => {
    const files = new Map<string, string>()
    const fs = {
      async mkdir() {},
      async writeFile(path: string, data: string | Uint8Array) {
        files.set(path, typeof data === 'string' ? data : new TextDecoder().decode(data))
      },
    }
    const result = await toSSG(app, fs, { dir: 'out' })

    expect(result.success).toBe(true)
    expect(files.get('out/robots.txt')).toContain('Sitemap:')
    expect(files.get('out/sitemap.xml')).toContain('<urlset')
  })
})
