import { ogImageUrl, releasesUrl, site } from './site'

/** Paths search engines should index; the sitemap lists exactly these. */
export const indexedPaths = ['/'] as const

/** schema.org description of the app, for the home page's JSON-LD. */
export const softwareApplication = {
  '@context': 'https://schema.org',
  '@type': 'SoftwareApplication',
  name: site.name,
  description: site.description,
  url: `${site.url}/`,
  image: ogImageUrl,
  operatingSystem: site.minimumMacOS,
  applicationCategory: 'DesignApplication',
  downloadUrl: releasesUrl,
  offers: { '@type': 'Offer', price: '0', priceCurrency: 'USD' },
} as const

/** JSON safe to inline in a <script>: no "</script>" can close it early. */
export function inlineJson(value: unknown): string {
  return JSON.stringify(value).replace(/</g, '\\u003c')
}

export const robotsTxt = `User-agent: *\nAllow: /\n\nSitemap: ${site.url}/sitemap.xml\n`

export const sitemapXml = [
  '<?xml version="1.0" encoding="UTF-8"?>',
  '<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">',
  ...indexedPaths.map((path) => `<url><loc>${site.url}${path}</loc></url>`),
  '</urlset>',
  '',
].join('\n')
