// POST /api/feedback: a visitor's comment on the coming-soon page. The Worker
// checks the Cloudflare Turnstile token first, then stores the message and the
// optional email in D1. Nothing else about the visitor is kept: the IP only
// travels to Turnstile for its check.
import { Hono } from 'hono'

export const MAX_MESSAGE = 2000
export const MAX_EMAIL = 254

const SITEVERIFY_URL = 'https://challenges.cloudflare.com/turnstile/v0/siteverify'
/** A Turnstile that hangs counts as a failed check instead of holding the request. */
const SITEVERIFY_TIMEOUT_MS = 5000
const EMAIL_SHAPE = /^[^\s@]+@[^\s@]+\.[^\s@]+$/

/** The slice of D1Database this route uses; a real D1 binding satisfies it. */
export interface FeedbackStore {
  prepare(query: string): { bind(...values: unknown[]): { run(): Promise<unknown> } }
}

export type FeedbackBindings = {
  DB?: FeedbackStore
  TURNSTILE_SECRET?: string
}

export interface Feedback {
  message: string
  email: string | null
  token: string
}

type Parsed = { ok: true; value: Feedback } | { ok: false; error: string }

const ERRORS = {
  message: 'Write a message first.',
  tooLong: `Keep the message to ${MAX_MESSAGE} characters or fewer.`,
  email: 'That email does not look right.',
  token: 'Verification is missing. Reload the page and try again.',
  verify: 'Verification failed. Reload the page and try again.',
  closed: 'Feedback is not open yet. Try again later.',
  store: 'Could not save your message. Try again in a moment.',
}

const text = (value: unknown) => (typeof value === 'string' ? value.trim() : '')

/** Validates a request body; the message is required, the email optional. */
export function parseFeedback(body: unknown): Parsed {
  const fields = typeof body === 'object' && body !== null ? (body as Record<string, unknown>) : {}
  const message = text(fields.message)
  if (!message) return { ok: false, error: ERRORS.message }
  if (message.length > MAX_MESSAGE) return { ok: false, error: ERRORS.tooLong }
  const email = text(fields.email)
  if (email && (email.length > MAX_EMAIL || !EMAIL_SHAPE.test(email))) return { ok: false, error: ERRORS.email }
  const token = text(fields.token)
  if (!token) return { ok: false, error: ERRORS.token }
  return { ok: true, value: { message, email: email || null, token } }
}

/** Asks Turnstile whether the token is genuine; any failure counts as a no. */
async function verifyTurnstile(token: string, secret: string, ip: string | undefined): Promise<boolean> {
  const form = new FormData()
  form.append('secret', secret)
  form.append('response', token)
  if (ip) form.append('remoteip', ip)
  try {
    const response = await fetch(SITEVERIFY_URL, { method: 'POST', body: form, signal: AbortSignal.timeout(SITEVERIFY_TIMEOUT_MS) })
    if (!response.ok) return false
    const result = (await response.json()) as { success?: unknown }
    return result.success === true
  } catch {
    return false
  }
}

export const feedback = new Hono<{ Bindings: FeedbackBindings }>()

feedback.post('/', async (c) => {
  const { DB, TURNSTILE_SECRET } = c.env ?? {}
  if (!DB || !TURNSTILE_SECRET) return c.json({ ok: false, error: ERRORS.closed }, 503)

  const body = await c.req.json().catch(() => null)
  const parsed = parseFeedback(body)
  if (!parsed.ok) return c.json({ ok: false, error: parsed.error }, 400)

  const ip = c.req.header('cf-connecting-ip')
  if (!(await verifyTurnstile(parsed.value.token, TURNSTILE_SECRET, ip))) {
    return c.json({ ok: false, error: ERRORS.verify }, 403)
  }

  try {
    await DB.prepare('INSERT INTO feedback (message, email) VALUES (?, ?)').bind(parsed.value.message, parsed.value.email).run()
  } catch {
    return c.json({ ok: false, error: ERRORS.store }, 500)
  }
  return c.json({ ok: true }, 201)
})
