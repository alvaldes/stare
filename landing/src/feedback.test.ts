import { afterEach, describe, expect, it, vi } from 'vitest'
import { MAX_EMAIL, MAX_MESSAGE, parseFeedback } from './feedback'
import app from './index'

/** A D1 stand-in that records every statement it runs. */
function fakeDb() {
  const runs: { query: string; values: unknown[] }[] = []
  return {
    runs,
    prepare(query: string) {
      return {
        bind(...values: unknown[]) {
          return {
            async run() {
              runs.push({ query, values })
              return { success: true }
            },
          }
        },
      }
    },
  }
}

/** Answers Turnstile's siteverify with `success`, recording what was sent. */
function stubTurnstile(success: boolean) {
  const calls: { url: string; body: FormData }[] = []
  vi.stubGlobal(
    'fetch',
    vi.fn(async (url: string, init: RequestInit) => {
      calls.push({ url, body: init.body as FormData })
      return new Response(JSON.stringify({ success }), { headers: { 'content-type': 'application/json' } })
    }),
  )
  return calls
}

function post(body: unknown, env: object, headers: Record<string, string> = {}) {
  return app.request(
    '/api/feedback',
    {
      method: 'POST',
      headers: { 'content-type': 'application/json', ...headers },
      body: typeof body === 'string' ? body : JSON.stringify(body),
    },
    env,
  )
}

afterEach(() => vi.unstubAllGlobals())

describe('parseFeedback', () => {
  it('keeps a trimmed message and drops an empty email', () => {
    expect(parseFeedback({ message: '  Love it  ', email: '  ', token: 't' })).toEqual({
      ok: true,
      value: { message: 'Love it', email: null, token: 't' },
    })
  })

  it('keeps an email when one is given', () => {
    expect(parseFeedback({ message: 'Hi', email: ' me@example.com ', token: 't' })).toEqual({
      ok: true,
      value: { message: 'Hi', email: 'me@example.com', token: 't' },
    })
  })

  it('refuses a missing or empty message', () => {
    expect(parseFeedback({ message: '   ', token: 't' })).toEqual({ ok: false, error: 'Write a message first.' })
    expect(parseFeedback({ token: 't' })).toEqual({ ok: false, error: 'Write a message first.' })
  })

  it('refuses a message or email past its limit', () => {
    expect(parseFeedback({ message: 'a'.repeat(MAX_MESSAGE + 1), token: 't' })).toEqual({
      ok: false,
      error: `Keep the message to ${MAX_MESSAGE} characters or fewer.`,
    })
    expect(parseFeedback({ message: 'Hi', email: `${'a'.repeat(MAX_EMAIL)}@x.io`, token: 't' })).toEqual({
      ok: false,
      error: 'That email does not look right.',
    })
  })

  it('refuses an email that does not look like one', () => {
    expect(parseFeedback({ message: 'Hi', email: 'not-an-email', token: 't' })).toEqual({
      ok: false,
      error: 'That email does not look right.',
    })
  })

  it('refuses a body without the verification token', () => {
    expect(parseFeedback({ message: 'Hi' })).toEqual({ ok: false, error: 'Verification is missing. Reload the page and try again.' })
    expect(parseFeedback(null)).toEqual({ ok: false, error: 'Write a message first.' })
  })
})

describe('POST /api/feedback', () => {
  it('verifies the token and stores the comment with its email', async () => {
    const DB = fakeDb()
    const calls = stubTurnstile(true)
    const res = await post({ message: 'Ship it', email: 'me@example.com', token: 'tok' }, { DB, TURNSTILE_SECRET: 'sec' }, {
      'cf-connecting-ip': '203.0.113.7',
    })

    expect(res.status).toBe(201)
    expect(await res.json()).toEqual({ ok: true })
    expect(calls).toHaveLength(1)
    expect(calls[0].url).toBe('https://challenges.cloudflare.com/turnstile/v0/siteverify')
    expect(calls[0].body.get('secret')).toBe('sec')
    expect(calls[0].body.get('response')).toBe('tok')
    expect(calls[0].body.get('remoteip')).toBe('203.0.113.7')
    expect(DB.runs).toEqual([{ query: 'INSERT INTO feedback (message, email) VALUES (?, ?)', values: ['Ship it', 'me@example.com'] }])
  })

  it('stores a comment without an email as null', async () => {
    const DB = fakeDb()
    stubTurnstile(true)
    const res = await post({ message: 'Anonymous', token: 'tok' }, { DB, TURNSTILE_SECRET: 'sec' })

    expect(res.status).toBe(201)
    expect(DB.runs[0].values).toEqual(['Anonymous', null])
  })

  it('stores nothing when verification fails', async () => {
    const DB = fakeDb()
    stubTurnstile(false)
    const res = await post({ message: 'Spam', token: 'bad' }, { DB, TURNSTILE_SECRET: 'sec' })

    expect(res.status).toBe(403)
    expect(await res.json()).toEqual({ ok: false, error: 'Verification failed. Reload the page and try again.' })
    expect(DB.runs).toEqual([])
  })

  it('stores nothing and skips verification for an invalid body', async () => {
    const DB = fakeDb()
    const calls = stubTurnstile(true)
    const res = await post({ message: '', token: 'tok' }, { DB, TURNSTILE_SECRET: 'sec' })

    expect(res.status).toBe(400)
    expect(await res.json()).toEqual({ ok: false, error: 'Write a message first.' })
    expect(calls).toEqual([])
    expect(DB.runs).toEqual([])
  })

  it('answers malformed JSON with a 400', async () => {
    const DB = fakeDb()
    stubTurnstile(true)
    const res = await post('{not json', { DB, TURNSTILE_SECRET: 'sec' })

    expect(res.status).toBe(400)
    expect(await res.json()).toEqual({ ok: false, error: 'Write a message first.' })
    expect(DB.runs).toEqual([])
  })

  it('says feedback is not set up when the database or secret is missing', async () => {
    const calls = stubTurnstile(true)
    for (const env of [{ TURNSTILE_SECRET: 'sec' }, { DB: fakeDb() }]) {
      const res = await post({ message: 'Hi', token: 'tok' }, env)
      expect(res.status).toBe(503)
      expect(await res.json()).toEqual({ ok: false, error: 'Feedback is not open yet. Try again later.' })
    }
    expect(calls).toEqual([])
  })

  it('treats an unreachable verifier as a failed check', async () => {
    const DB = fakeDb()
    vi.stubGlobal('fetch', vi.fn(async () => Promise.reject(new Error('offline'))))
    const res = await post({ message: 'Hi', token: 'tok' }, { DB, TURNSTILE_SECRET: 'sec' })

    expect(res.status).toBe(403)
    expect(DB.runs).toEqual([])
  })

  it('keeps unknown paths on the 404 page', async () => {
    const res = await app.request('/api/nope')
    expect(res.status).toBe(404)
  })
})

describe('Turnstile timeout', () => {
  it('sends the check with an abort signal and treats an abort as a failed check', async () => {
    const DB = fakeDb()
    const signals: (AbortSignal | null | undefined)[] = []
    vi.stubGlobal(
      'fetch',
      vi.fn(async (_url: string, init: RequestInit) => {
        signals.push(init.signal)
        throw new DOMException('The operation timed out.', 'TimeoutError')
      }),
    )
    const res = await post({ message: 'Hi', token: 'tok' }, { DB, TURNSTILE_SECRET: 'sec' })

    expect(signals[0]).toBeInstanceOf(AbortSignal)
    expect(res.status).toBe(403)
    expect(DB.runs).toEqual([])
  })
})
