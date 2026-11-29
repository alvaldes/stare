// Sends the feedback form to the Worker (src/feedback.ts) and shows the answer
// in place. Turnstile tokens are single-use, so the widget resets after every
// attempt, sent or not.

export interface FeedbackPayload {
  message: string
  email: string
  token: string
}

export interface SendResult {
  ok: boolean
  message: string
}

type Fetcher = (input: string, init: RequestInit) => Promise<Response>

export async function sendFeedback(payload: FeedbackPayload, fetcher: Fetcher = fetch): Promise<SendResult> {
  let response: Response
  try {
    response = await fetcher('/api/feedback', {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify(payload),
    })
  } catch {
    return { ok: false, message: 'Could not reach the server. Check your connection and try again.' }
  }
  const data = (await response.json().catch(() => null)) as { ok?: unknown; error?: unknown } | null
  if (response.ok && data?.ok === true) return { ok: true, message: 'Thanks! Your message is in.' }
  if (typeof data?.error === 'string') return { ok: false, message: data.error }
  return { ok: false, message: 'Could not send your message. Try again in a moment.' }
}

declare global {
  interface Window {
    turnstile?: { reset(widget?: string | HTMLElement): void }
  }
}

export function mountFeedback(form: HTMLFormElement): void {
  const status = form.querySelector<HTMLElement>('[data-feedback-status]')
  const button = form.querySelector<HTMLButtonElement>('button[type="submit"]')
  form.addEventListener('submit', async (event) => {
    event.preventDefault()
    const data = new FormData(form)
    const field = (name: string) => String(data.get(name) ?? '')
    if (button) button.disabled = true
    if (status) status.textContent = 'Sending…'
    const result = await sendFeedback({ message: field('message'), email: field('email'), token: field('cf-turnstile-response') })
    if (status) {
      status.textContent = result.message
      status.classList.toggle('text-ink-red', !result.ok)
    }
    if (result.ok) form.reset()
    window.turnstile?.reset()
    if (button) button.disabled = false
  })
}
