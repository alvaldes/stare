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
| T1 | S2 | inline | done (RED: missing module, GREEN: 2 tests) | d091d1b |
| T2 | S3, S4 | inline (Risk: item 2, Turnstile verification and a secret) | done (RED/GREEN: 14 tests; verifier PASS S3, S4) | 12d1a68, f5cc6e9 |
| T3 | S1, S3 | inline | done (RED/GREEN: 8 tests; browser submit stored a row in local D1) | d0e8a36 |
| T4 | S2, S3 | inline + user (create D1, Turnstile widget, secret, analytics token) | done: D1 created and migrated; analytics token and Turnstile site key set; secret set by the user; deployed as version 9730bf8b | 12d1a68, d13cb7d, beda5e9 |

## Log

- **L1** (2026-11-28, user, verbatim): "dale, haz el ajuste 1. pero el ajuste 2 se resulve con un poco de telemetria en la pagina y quizas un formulario para que las personas dejen sus comentarios sin necesidad de poner su email aun que siquieren pueden dejarlo (algo tipo opcional). No se si firebase tenga analitica gratis pero sino vale la pena revisar https://plausible.io"
- **L2** (2026-11-28, evidence): Plausible has no free cloud plan, only a 30-day trial and then from 9 USD a month. Firebase / Google Analytics is free but uses cookies, which means a consent banner and clashes with the page's local-only message. Cloudflare Web Analytics is free, cookieless and on the platform the landing already uses.
- **L3** (2026-11-28, user, verbatim): "si dale", accepting Cloudflare Web Analytics, D1 and Turnstile.
- **L4** (2026-11-28, evidence): D1 `stare-feedback` (id 466a09c0-da0b-4b95-b166-a4fca8524c61) created in WNAM, `0001_feedback.sql` applied with `--remote` and `--local`.
- **L5** (2026-11-28, verification): the independent verifier passed S3 and S4 on 12d1a68 with 11 scratch probes and no blockers. Taken from its advisories: a 5-second siteverify timeout and an exact limit message (f5cc6e9). Left as is: no hostname or action check on siteverify, and UTF-16 length counting.
- **L6** (2026-11-28, evidence): `vite dev` with the test keys: the form posted from the browser, the page answered "Thanks! Your message is in.", and local D1 held the row (message plus email). The probe row was deleted afterwards. Suite: 137 tests pass, `tsc` is clean, the build prerenders.
- **L7** (next step): the user creates the Turnstile widget and the Web Analytics site, then pastes the site key and the token into `src/site.ts`, runs `wrangler secret put TURNSTILE_SECRET` and deploys. The Engram mirror is pending, because mem_save refused while several runtime sessions were active.
- **L8** (2026-11-28, evidence): deployed to https://stare.alvaldes.workers.dev (version 9730bf8b-baaa-4329-b300-0776e8fe2d42) with the `DB` binding and the `TURNSTILE_SECRET` secret. Smoke test: the page carries the beacon token, the site key and the Feedback link; a fake token gets 403 "Verification failed…"; an empty message gets 400; `/.dev.vars` gets 404; remote D1 holds 0 rows afterwards. The native review stayed open: all three reviewers failed with "Fable 5.2 requires usage credits"; it waits on the user's decision.
