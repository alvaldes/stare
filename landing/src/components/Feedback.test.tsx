import { describe, expect, it } from 'vitest'
import { Feedback } from './Feedback'

const render = async (siteKey: string) => (await (<Feedback siteKey={siteKey} />).toString()).toString()

describe('feedback section', () => {
  it('asks for a required message and an optional email', async () => {
    const html = await render('site-key')
    expect(html).toContain('id="feedback"')
    expect(html).toMatch(/<textarea[^>]*name="message"[^>]*required/)
    expect(html).toContain('maxlength="2000"')
    expect(html).toMatch(/<input[^>]*type="email"[^>]*name="email"/)
    expect(html).not.toMatch(/<input[^>]*name="email"[^>]*required/)
    expect(html).toContain('optional')
  })

  it('carries the Turnstile widget for the configured site key', async () => {
    const html = await render('site-key')
    expect(html).toContain('class="cf-turnstile" data-sitekey="site-key"')
    expect(html).toContain('src="https://challenges.cloudflare.com/turnstile/v0/api.js"')
  })

  it('says what is stored', async () => {
    expect(await render('site-key')).toContain('Only your message, and your email if you add one, are stored.')
  })

  it('stays off the page until a site key is configured', async () => {
    expect(await render('')).toBe('')
  })
})
