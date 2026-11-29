import { describe, expect, it, vi } from 'vitest'
import { sendFeedback } from './feedback'

const answer = (status: number, body: unknown) =>
  vi.fn(async () => new Response(JSON.stringify(body), { status, headers: { 'content-type': 'application/json' } }))

describe('sendFeedback', () => {
  const payload = { message: 'Nice', email: '', token: 'tok' }

  it('posts the payload as JSON to the Worker and thanks the visitor', async () => {
    const fetcher = answer(201, { ok: true })
    expect(await sendFeedback(payload, fetcher)).toEqual({ ok: true, message: 'Thanks! Your message is in.' })
    expect(fetcher).toHaveBeenCalledWith('/api/feedback', {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify(payload),
    })
  })

  it("shows the Worker's own error", async () => {
    const fetcher = answer(400, { ok: false, error: 'Write a message first.' })
    expect(await sendFeedback(payload, fetcher)).toEqual({ ok: false, message: 'Write a message first.' })
  })

  it('falls back to a generic error when the answer is not JSON', async () => {
    const fetcher = vi.fn(async () => new Response('oops', { status: 502 }))
    expect(await sendFeedback(payload, fetcher)).toEqual({ ok: false, message: 'Could not send your message. Try again in a moment.' })
  })

  it('says so when the server cannot be reached', async () => {
    const fetcher = vi.fn(async () => Promise.reject(new Error('offline')))
    expect(await sendFeedback(payload, fetcher)).toEqual({
      ok: false,
      message: 'Could not reach the server. Check your connection and try again.',
    })
  })
})
