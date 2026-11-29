// Cloudflare Web Analytics: page views and referrers with no cookies and no
// localStorage, so the page needs no consent banner. The token is public; it
// only names the site in the Cloudflare dashboard.

const BEACON_URL = 'https://static.cloudflareinsights.com/beacon.min.js'

/** The beacon script, or nothing while no token is configured. */
export function AnalyticsBeacon({ token }: { token: string }) {
  if (!token) return null
  return <script defer src={BEACON_URL} data-cf-beacon={JSON.stringify({ token })} />
}
