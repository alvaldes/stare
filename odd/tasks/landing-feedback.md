# Landing feedback: page analytics and an anonymous feedback form

Objective: measure interest in the coming-soon landing and let visitors leave a comment, email optional.
Branch: `feat/landing-feedback`. Delivery: ask-on-risk. Test runner: `npx vitest run` in `landing/`.

## Specs

- **S1** (verbatim): "el ajuste 2 se resulve con un poco de telemetria en la pagina y quizas un formulario para que las personas dejen sus comentarios sin necesidad de poner su email aun que siquieren pueden dejarlo (algo tipo opcional)."
- **S2** (decision, L3): the telemetry is Cloudflare Web Analytics: free, no cookies, no localStorage. The page loads its beacon only when a token is configured.
- **S3** (decision, L3): the form posts to the landing's own Worker (`POST /api/feedback`), which checks a Cloudflare Turnstile token and stores the comment in Cloudflare D1. The message is required and the email is optional; the form says what is stored.
- **S4** (assumption): limits are a 2000-character message and a 254-character email; an email, when given, must look like one. A failed check answers with a JSON error and stores nothing.

## Tasks

| ID | Specs | Route | Status | Commit |
|----|-------|-------|--------|--------|
| T1 | S2 | inline | pending | |
| T2 | S3, S4 | inline (Risk: item 2, Turnstile verification and a secret) | pending | |
| T3 | S1, S3 | inline | pending | |
| T4 | S2, S3 | inline + user (create D1, Turnstile widget, secret, analytics token) | pending | |

## Log

- **L1** (2026-11-28, user, verbatim): "dale, haz el ajuste 1. pero el ajuste 2 se resulve con un poco de telemetria en la pagina y quizas un formulario para que las personas dejen sus comentarios sin necesidad de poner su email aun que siquieren pueden dejarlo (algo tipo opcional). No se si firebase tenga analitica gratis pero sino vale la pena revisar https://plausible.io"
- **L2** (2026-11-28, evidence): Plausible has no free cloud plan, only a 30-day trial and then from 9 USD a month. Firebase / Google Analytics is free but uses cookies, which means a consent banner and clashes with the page's local-only message. Cloudflare Web Analytics is free, cookieless and on the platform the landing already uses.
- **L3** (2026-11-28, user, verbatim): "si dale", accepting Cloudflare Web Analytics, D1 and Turnstile.
