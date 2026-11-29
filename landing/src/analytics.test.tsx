import { describe, expect, it } from 'vitest'
import { AnalyticsBeacon } from './analytics'

describe('Cloudflare Web Analytics beacon', () => {
  it('loads the beacon with the site token when one is configured', async () => {
    const html = (await (<AnalyticsBeacon token="abc123" />).toString()).toString()
    expect(html).toContain('src="https://static.cloudflareinsights.com/beacon.min.js"')
    expect(html).toContain('defer')
    expect(html).toContain('data-cf-beacon="{&quot;token&quot;:&quot;abc123&quot;}"')
  })

  it('renders nothing without a token, so no request leaves the page', async () => {
    const html = (await (<AnalyticsBeacon token="" />).toString()).toString()
    expect(html).toBe('')
  })
})
