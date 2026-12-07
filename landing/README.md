# Stare landing

The public website for Stare, with an in-browser demo of the drawing tools.
It is built with [Hono](https://hono.dev/) and deployed to Cloudflare Workers
on the free plan.

## Run it

```sh
pnpm install
pnpm dev        # Vite dev server with hot reload
pnpm test       # unit tests (Vitest)
pnpm typecheck  # TypeScript, no emit
pnpm build      # production build plus static prerender
pnpm preview    # serve the production build locally
```

From the repository root, [mise](https://mise.jdx.dev/) runs the dev server in
either state of the release (`mise trust` once, the first time):

```sh
mise run landing:dev        # as it is today: countdown to the release
mise run landing:launched   # as it will look once the release is out
```

The launched preview sets `VITE_PREVIEW_LAUNCHED=1`, which only a dev server
reads: the page's clock sits just past `site.releaseAt` and the download is a
stand-in for the first release, 1.0.0, so there is no countdown, the pill
says "Out now" and the buttons download. A production build ignores it; it
switches by the real clock and the real GitHub release.

## How the page is built

```
src/index.tsx          Hono app: one route per page
src/renderer.tsx       <html> shell, rendered with hono/jsx
src/seo.ts             JSON-LD, robots.txt and sitemap.xml, all from site.url
src/pages/home.tsx     the landing, assembled from sections
src/components/        server components (hono/jsx)
src/client/            browser code: demo UI (hono/jsx/dom), download links
src/demo/              drawing model shared with the client, mirrored from StareCore
scripts/prerender.ts   turns every route into static HTML with hono/ssg
scripts/og.ts          renders og.png (1200x630 link preview) and apple-touch-icon.png
```

`pnpm build` runs `vite build` and then `scripts/prerender.ts`. That script
imports the built Worker and calls `toSSG`, which writes `index.html`, `robots.txt` and `sitemap.xml` next to
the client assets in `dist/client`. Then `scripts/og.ts` renders `og.png` and
`apple-touch-icon.png` there
with satori (layout and text, in the landing's font) and resvg (SVG to PNG);
both are dev dependencies that only run in the build, never in the Worker.

## Why it costs nothing

On the Workers Free plan, requests that run Worker code are capped at 100,000
per day, but static asset requests are free and unlimited. Every page is
prerendered into static assets, so visiting the landing never runs the Worker.
Only unknown paths reach it, and it answers them with the 404 page
(`src/pages/notfound.tsx`, status 404, `noindex`).

The demo runs entirely in the browser. The download button asks the GitHub API
for the latest release from the visitor's browser and shows "Coming soon" until
a release exists. Neither uses Cloudflare.

Do not add Cloudflare products that are billed (R2 beyond the free tier,
Workers Paid features) without changing this section first.

## Deploy

```sh
pnpm wrangler login   # once, opens the browser
pnpm wrangler whoami  # check which account you are on
pnpm run deploy       # build, prerender, upload
```

Use `pnpm run deploy`, not `pnpm deploy`: `deploy` is also a built-in pnpm
command (it copies a workspace package to a folder) and wins over the script.

The Worker is named `stare` (see `wrangler.jsonc`). The first deploy
prints its address, `https://stare.<your-subdomain>.workers.dev`.

## Keeping the demo faithful

`src/demo/model.ts` copies the tools, shortcuts, inks, line widths and badge
size from `Sources/StareCore`. When those change in the app, update the model
and the tests in `src/demo/session.test.ts`.
